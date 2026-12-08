//! NVIDIA DLSS Ray Reconstruction (DLSS-RR / `nvngx_dlssd.dll`) G-buffer
//! capture, `SpecularHitDistance` snapshot, and unpack pass for `dlss-rr`.
//!
//! The title's FidelityFX upscaler dispatch (`ffxDispatch`) only supplies
//! colour, depth, motion vectors, exposure and output. DLSS-RR additionally
//! uses Diffuse Albedo, Specular Albedo, World Normals, Roughness, the camera's
//! WorldToView / ViewToClip matrices, and optional `DLSSD.SpecularHitDistance`.
//!
//! On this title every full opaque G-buffer MRT draw binds 6 targets + depth:
//!   RT0 (`R8G8B8A8_TYPELESS`): `.rgb` sRGB diffuse albedo, `.a` material id
//!   RT1 (`R8G8B8A8_UNORM`):    `.x` smoothness (`1 - roughness`), `.yzw` 24-bit 12:12 octahedral world normal
//!   RT2 (`R8G8B8A8_UNORM`):    `.rgb` double-sqrt-compressed specular reflectance (`o = sqrt(1 - sqrt(1 - F0))`)
//!   RT3 (`R8G8B8A8_UNORM`):    cavity / AO / shading flags
//!   RT4 (`R16G16_FLOAT`):      motion vectors (identical resource to `ffxDispatch` `vectors`)
//!   RT5 (`R8G8B8A8_UNORM`):    subsurface / cloth
//!   Depth (`R32G8X24_TYPELESS`): hardware depth (identical resource to `ffxDispatch` `depth`)
//!
//! Additionally, when `CS_TemporalResolve2_Opaque_FrameStatistics` (`71883e40620a567a`)
//! runs, `Srv s1+16` holds the half-resolution (`(W/2) x (H/2)` in top-left quadrant)
//! signed world-space specular ray hit distance produced by `SpatialFilter_Std` /
//! `SpatialFilter` before that texture is aliased later in the frame. [`snapshot_hit_distance`]
//! copies that half-resolution subrect into a persistent 4-slot ring, and [`unpack`]
//! upsamples and sanitizes it into a full-resolution `R16_FLOAT` guide buffer for
//! `DLSSD.SpecularHitDistance`.

use std::ffi::c_void;
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering::Relaxed};
use std::sync::{Arc, Mutex, OnceLock};

use windows::Win32::Graphics::Direct3D12::*;
use windows::Win32::Graphics::Dxgi::Common::*;
use windows::core::Interface;

use super::{CameraFrame, config};

use crate::host::{HostList, transition};
use crate::object::This;

struct HitSnapPool {
    half_size: [u32; 2],
    textures: Vec<Arc<HitTexture>>,
}

// SAFETY: D3D12 resources are free-threaded.
unsafe impl Send for HitSnapPool {}
unsafe impl Sync for HitSnapPool {}

#[derive(Clone)]
struct HitEntry {
    vectors: usize,
    depth: usize,
    snap: Arc<HitTexture>,
    frame: u64,
}

// SAFETY: D3D12 resources are free-threaded.
unsafe impl Send for HitEntry {}
unsafe impl Sync for HitEntry {}

struct HitTexture(ID3D12Resource);
// SAFETY: D3D12 objects are free-threaded.
unsafe impl Send for HitTexture {}
unsafe impl Sync for HitTexture {}

static HIT_POOL: Mutex<Option<HitSnapPool>> = Mutex::new(None);
static PREV_VIEW: Mutex<Option<(u64, [u32; 2], CameraFrame)>> = Mutex::new(None);
static HIT_RING: Mutex<Vec<HitEntry>> = Mutex::new(Vec::new());

fn make_texture(
    device: &ID3D12Device,
    size: [u32; 2],
    format: DXGI_FORMAT,
    uav: bool,
) -> windows::core::Result<ID3D12Resource> {
    let heap = D3D12_HEAP_PROPERTIES {
        Type: D3D12_HEAP_TYPE_DEFAULT,
        ..Default::default()
    };
    let desc = D3D12_RESOURCE_DESC {
        Dimension: D3D12_RESOURCE_DIMENSION_TEXTURE2D,
        Alignment: 0,
        Width: u64::from(size[0]),
        Height: size[1],
        DepthOrArraySize: 1,
        MipLevels: 1,
        Format: format,
        SampleDesc: DXGI_SAMPLE_DESC {
            Count: 1,
            Quality: 0,
        },
        Layout: D3D12_TEXTURE_LAYOUT_UNKNOWN,
        Flags: if uav {
            D3D12_RESOURCE_FLAG_ALLOW_UNORDERED_ACCESS
        } else {
            D3D12_RESOURCE_FLAG_NONE
        },
    };
    let mut made: Option<ID3D12Resource> = None;
    // SAFETY: plain committed texture creation.
    unsafe {
        device.CreateCommittedResource(
            &heap,
            D3D12_HEAP_FLAG_NONE,
            &desc,
            REST_STATE,
            None,
            &mut made,
        )?;
    }
    let tex = made.ok_or_else(windows::core::Error::empty)?;
    crate::hostmem::committed(crate::hostmem::Pool::Sharpen, &heap, &tex);
    Ok(tex)
}

fn hit_snap_texture(device: &ID3D12Device, half_size: [u32; 2]) -> Option<Arc<HitTexture>> {
    let mut slot = HIT_POOL.lock().unwrap_or_else(|e| e.into_inner());
    if slot.as_ref().is_none_or(|p| p.half_size != half_size) {
        *slot = Some(HitSnapPool {
            half_size,
            textures: Vec::new(),
        });
    }
    let pool = slot.as_mut()?;
    if let Some(free) = pool.textures.iter().find(|t| Arc::strong_count(t) == 1) {
        return Some(free.clone());
    }
    if pool.textures.len() >= 8 {
        return None;
    }
    let fresh = Arc::new(HitTexture(
        make_texture(device, half_size, DXGI_FORMAT_R16G16B16A16_FLOAT, false).ok()?,
    ));
    pool.textures.push(fresh.clone());
    Some(fresh)
}

pub(crate) fn clear_view_history() {
    *PREV_VIEW.lock().unwrap_or_else(|e| e.into_inner()) = None;
}

pub(super) fn clear_history() {
    clear_view_history();
    HIT_RING.lock().unwrap_or_else(|e| e.into_inner()).clear();
    *HIT_POOL.lock().unwrap_or_else(|e| e.into_inner()) = None;
    if let Some(pass) = PASS.get().and_then(Option::as_ref) {
        pass.targets
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .clear();
    }
}

/// Snapshots the top-left `(W/2) x (H/2)` specular ray hit-distance subrect of
/// `hit_src` (`Srv s1+16` of `71883e40620a567a`) before the title aliases it.
/// Uses `CopyTextureRegion` + enhanced barriers on `hit_src` so the currently
/// bound compute pipeline, root signature, and descriptor heaps stay intact.
pub(crate) fn snapshot_hit_distance(list: &HostList, vectors: usize, depth: usize, hit_src: usize) {
    if vectors == 0 || depth == 0 || hit_src == 0 {
        return;
    }
    let Some(texture) = crate::resource::host_resource(hit_src as This) else {
        return;
    };
    let Some(host_texture) = crate::resource::host_copy(hit_src as This) else {
        return;
    };
    let Some(layout) = list.layout_now(&host_texture) else {
        return;
    };
    // SAFETY: a live D3D12 texture resource.
    let desc = unsafe { texture.GetDesc() };
    if desc.Dimension != D3D12_RESOURCE_DIMENSION_TEXTURE2D
        || desc.Format != DXGI_FORMAT_R16G16B16A16_FLOAT
        || desc.DepthOrArraySize != 1
        || desc.MipLevels != 1
        || desc.SampleDesc.Count != 1
        || desc.Width < 2
        || desc.Height < 2
    {
        return;
    }
    let half_size = [(desc.Width as u32) / 2, desc.Height / 2];
    let Some(host) = crate::host::host() else {
        return;
    };
    let Some(lease) = hit_snap_texture(&host.device, half_size) else {
        return;
    };
    let snap = &lease.0;

    let [to, back] = crate::barriers::around(
        texture,
        crate::barriers::WHOLE,
        layout,
        crate::barriers::ACCESS_COPY_SOURCE,
    );
    let src_box = D3D12_BOX {
        left: 0,
        top: 0,
        front: 0,
        right: half_size[0],
        bottom: half_size[1],
        back: 1,
    };
    // SAFETY: `snap` and `texture` are live for the duration of this scope and kept
    // alive on `list` below; `transmute_copy` populates `ManuallyDrop` without extra Drop.
    unsafe {
        let dst_loc = D3D12_TEXTURE_COPY_LOCATION {
            pResource: std::mem::transmute_copy(snap),
            Type: D3D12_TEXTURE_COPY_TYPE_SUBRESOURCE_INDEX,
            Anonymous: D3D12_TEXTURE_COPY_LOCATION_0 {
                SubresourceIndex: 0,
            },
        };
        let src_loc = D3D12_TEXTURE_COPY_LOCATION {
            pResource: std::mem::transmute_copy(texture),
            Type: D3D12_TEXTURE_COPY_TYPE_SUBRESOURCE_INDEX,
            Anonymous: D3D12_TEXTURE_COPY_LOCATION_0 {
                SubresourceIndex: 0,
            },
        };
        list.list
            .ResourceBarrier(&[transition(snap, REST_STATE, D3D12_RESOURCE_STATE_COPY_DEST)]);
        crate::barriers::record_textures(&list.list, std::slice::from_ref(&to));
        list.list
            .CopyTextureRegion(&dst_loc, 0, 0, 0, &src_loc, Some(&src_box));
        crate::barriers::record_textures(&list.list, std::slice::from_ref(&back));
        list.list
            .ResourceBarrier(&[transition(snap, D3D12_RESOURCE_STATE_COPY_DEST, REST_STATE)]);
    }
    list.hold(Box::new(lease.clone()));
    list.hold(Box::new(host_texture));

    let mut ring = HIT_RING.lock().unwrap_or_else(|e| e.into_inner());
    if let Some(existing) = ring
        .iter_mut()
        .find(|e| e.vectors == vectors && e.depth == depth)
    {
        existing.snap = lease;
        existing.frame = crate::frame::current();
    } else {
        if ring.len() >= 8 {
            ring.remove(0);
        }
        ring.push(HitEntry {
            vectors,
            depth,
            snap: lease,
            frame: crate::frame::current(),
        });
    }

    static LOGGED: AtomicBool = AtomicBool::new(false);
    if !LOGGED.swap(true, Relaxed) {
        tracing::info!(
            half_size = format_args!("{}x{}", half_size[0], half_size[1]),
            "DLSS-RR: captured first RT reflection SpecularHitDistance snapshot"
        );
    }
}

fn take_hit_snap(vectors: This, depth: This) -> Option<Arc<HitTexture>> {
    if !config::hit_distance_wanted() {
        return None;
    }
    let (v, d) = (vectors as usize, depth as usize);
    let mut ring = HIT_RING.lock().unwrap_or_else(|e| e.into_inner());
    let pos = ring.iter().rposition(|e| e.vectors == v && e.depth == d)?;
    let entry = ring.remove(pos);
    (entry.frame == crate::frame::current()).then_some(entry.snap)
}

/// Resting state of our unpacked textures between dispatches (ready for NGX to read).
const REST_STATE: D3D12_RESOURCE_STATES = D3D12_RESOURCE_STATES(
    D3D12_RESOURCE_STATE_NON_PIXEL_SHADER_RESOURCE.0 | D3D12_RESOURCE_STATE_PIXEL_SHADER_RESOURCE.0,
);

/// 11 views per dispatch (t0..t5 SRVs + u0..u4 UAVs) x 16 ring slots = 176 descriptors.
const VIEWS_PER_PASS: u32 = 11;

fn depth_srv_format(fmt: DXGI_FORMAT) -> Option<DXGI_FORMAT> {
    match fmt {
        DXGI_FORMAT_R32G8X24_TYPELESS
        | DXGI_FORMAT_D32_FLOAT_S8X24_UINT
        | DXGI_FORMAT_R32_FLOAT_X8X24_TYPELESS => Some(DXGI_FORMAT_R32_FLOAT_X8X24_TYPELESS),
        DXGI_FORMAT_R32_TYPELESS | DXGI_FORMAT_D32_FLOAT | DXGI_FORMAT_R32_FLOAT => {
            Some(DXGI_FORMAT_R32_FLOAT)
        }
        DXGI_FORMAT_R24G8_TYPELESS
        | DXGI_FORMAT_D24_UNORM_S8_UINT
        | DXGI_FORMAT_R24_UNORM_X8_TYPELESS => Some(DXGI_FORMAT_R24_UNORM_X8_TYPELESS),
        DXGI_FORMAT_R16_TYPELESS | DXGI_FORMAT_D16_UNORM | DXGI_FORMAT_R16_UNORM => {
            Some(DXGI_FORMAT_R16_UNORM)
        }
        _ => None,
    }
}

fn mv_srv_format(fmt: DXGI_FORMAT) -> Option<DXGI_FORMAT> {
    match fmt {
        DXGI_FORMAT_R16G16_TYPELESS | DXGI_FORMAT_R16G16_FLOAT => Some(DXGI_FORMAT_R16G16_FLOAT),
        DXGI_FORMAT_R32G32_TYPELESS | DXGI_FORMAT_R32G32_FLOAT => Some(DXGI_FORMAT_R32G32_FLOAT),
        DXGI_FORMAT_R16G16B16A16_TYPELESS | DXGI_FORMAT_R16G16B16A16_FLOAT => {
            Some(DXGI_FORMAT_R16G16B16A16_FLOAT)
        }
        DXGI_FORMAT_R32G32B32A32_TYPELESS | DXGI_FORMAT_R32G32B32A32_FLOAT => {
            Some(DXGI_FORMAT_R32G32B32A32_FLOAT)
        }
        _ => None,
    }
}

const UNPACK_HLSL: &str = include_str!("shaders/guides.hlsl");

static GIVEN_UP: OnceLock<String> = OnceLock::new();
static UNPACKED_COUNT: AtomicU64 = AtomicU64::new(0);

fn give_up(why: String) {
    if GIVEN_UP.set(why.clone()).is_ok() {
        tracing::warn!(
            "DLSS-RR: G-buffer unpack pass given up for the run; falling back to DLSS-SR: {why}"
        );
    }
}

struct UnpackTargets {
    size: [u32; 2],
    diffuse: ID3D12Resource,
    specular: ID3D12Resource,
    normal_roughness: ID3D12Resource,
    hit_distance: ID3D12Resource,
    spec_mvec: ID3D12Resource,
}

// SAFETY: D3D12 resources are free-threaded.
unsafe impl Send for UnpackTargets {}
unsafe impl Sync for UnpackTargets {}

struct HeapPool(Vec<ID3D12DescriptorHeap>);
unsafe impl Send for HeapPool {}
static FREE_HEAPS: Mutex<HeapPool> = Mutex::new(HeapPool(Vec::new()));

struct HeapLease(Option<ID3D12DescriptorHeap>);
// SAFETY: D3D12 descriptor heaps are free-threaded.
unsafe impl Send for HeapLease {}

impl Drop for HeapLease {
    fn drop(&mut self) {
        if let Some(heap) = self.0.take() {
            let mut free = FREE_HEAPS.lock().unwrap_or_else(|e| e.into_inner());
            if free.0.len() < 8 {
                free.0.push(heap);
            }
        }
    }
}

fn descriptor_heap(device: &ID3D12Device) -> Option<HeapLease> {
    let recycled = FREE_HEAPS.lock().unwrap_or_else(|e| e.into_inner()).0.pop();
    let heap = match recycled {
        Some(heap) => heap,
        None => unsafe {
            device
                .CreateDescriptorHeap(&D3D12_DESCRIPTOR_HEAP_DESC {
                    Type: D3D12_DESCRIPTOR_HEAP_TYPE_CBV_SRV_UAV,
                    NumDescriptors: VIEWS_PER_PASS,
                    Flags: D3D12_DESCRIPTOR_HEAP_FLAG_SHADER_VISIBLE,
                    NodeMask: 0,
                })
                .ok()?
        },
    };
    Some(HeapLease(Some(heap)))
}

struct Pass {
    root: ID3D12RootSignature,
    pipeline: ID3D12PipelineState,
    targets: Mutex<Vec<Arc<UnpackTargets>>>,
}

// SAFETY: D3D12 objects are free-threaded.
unsafe impl Send for Pass {}
unsafe impl Sync for Pass {}

static PASS: OnceLock<Option<Pass>> = OnceLock::new();

fn pass(device: &ID3D12Device) -> Option<&'static Pass> {
    PASS.get_or_init(|| {
        Pass::new(device)
            .map_err(|e| give_up(format!("init failed ({e})")))
            .ok()
    })
    .as_ref()
}

impl Pass {
    fn new(device: &ID3D12Device) -> windows::core::Result<Pass> {
        use windows::core::s;
        let ranges = [
            D3D12_DESCRIPTOR_RANGE {
                RangeType: D3D12_DESCRIPTOR_RANGE_TYPE_SRV,
                NumDescriptors: 6,
                BaseShaderRegister: 0,
                RegisterSpace: 0,
                OffsetInDescriptorsFromTableStart: 0,
            },
            D3D12_DESCRIPTOR_RANGE {
                RangeType: D3D12_DESCRIPTOR_RANGE_TYPE_UAV,
                NumDescriptors: 5,
                BaseShaderRegister: 0,
                RegisterSpace: 0,
                OffsetInDescriptorsFromTableStart: 6,
            },
        ];
        let params = [
            crate::host::root_param_constants(0, 40),
            D3D12_ROOT_PARAMETER {
                ParameterType: D3D12_ROOT_PARAMETER_TYPE_DESCRIPTOR_TABLE,
                Anonymous: D3D12_ROOT_PARAMETER_0 {
                    DescriptorTable: D3D12_ROOT_DESCRIPTOR_TABLE {
                        NumDescriptorRanges: ranges.len() as u32,
                        pDescriptorRanges: ranges.as_ptr(),
                    },
                },
                ShaderVisibility: D3D12_SHADER_VISIBILITY_ALL,
            },
        ];
        let desc = D3D12_ROOT_SIGNATURE_DESC {
            NumParameters: params.len() as u32,
            pParameters: params.as_ptr(),
            NumStaticSamplers: 0,
            pStaticSamplers: std::ptr::null(),
            Flags: D3D12_ROOT_SIGNATURE_FLAG_NONE,
        };
        let code = crate::host::compile(UNPACK_HLSL, s!("main"), s!("cs_5_1"))?;
        // SAFETY: live descriptors, bytecode, and device.
        unsafe {
            let mut blob: Option<windows::Win32::Graphics::Direct3D::ID3DBlob> = None;
            D3D12SerializeRootSignature(&desc, D3D_ROOT_SIGNATURE_VERSION_1, &mut blob, None)?;
            let blob = blob.ok_or_else(windows::core::Error::empty)?;
            let bytes = std::slice::from_raw_parts(
                blob.GetBufferPointer().cast::<u8>(),
                blob.GetBufferSize(),
            );
            let root: ID3D12RootSignature = device.CreateRootSignature(0, bytes)?;
            let pipeline: ID3D12PipelineState =
                device.CreateComputePipelineState(&D3D12_COMPUTE_PIPELINE_STATE_DESC {
                    pRootSignature: std::mem::transmute_copy(&root),
                    CS: D3D12_SHADER_BYTECODE {
                        pShaderBytecode: code.as_ptr().cast(),
                        BytecodeLength: code.len(),
                    },
                    ..Default::default()
                })?;
            Ok(Pass {
                root,
                pipeline,
                targets: Mutex::new(Vec::new()),
            })
        }
    }

    fn targets(&self, device: &ID3D12Device, size: [u32; 2]) -> Option<Arc<UnpackTargets>> {
        let mut slot = self.targets.lock().unwrap_or_else(|e| e.into_inner());
        slot.retain(|t| t.size == size || Arc::strong_count(t) != 1);
        if let Some(t) = slot
            .iter()
            .find(|t| t.size == size && Arc::strong_count(t) == 1)
        {
            return Some(t.clone());
        }
        if slot.len() >= 8 {
            return None;
        }
        let made = (|| -> windows::core::Result<UnpackTargets> {
            Ok(UnpackTargets {
                size,
                diffuse: make_texture(device, size, DXGI_FORMAT_R16G16B16A16_FLOAT, true)?,
                specular: make_texture(device, size, DXGI_FORMAT_R16G16B16A16_FLOAT, true)?,
                normal_roughness: make_texture(device, size, DXGI_FORMAT_R16G16B16A16_FLOAT, true)?,
                hit_distance: make_texture(device, size, DXGI_FORMAT_R16_FLOAT, true)?,
                spec_mvec: make_texture(device, size, DXGI_FORMAT_R16G16_FLOAT, true)?,
            })
        })();
        match made {
            Ok(t) => {
                let arc = Arc::new(t);
                slot.push(arc.clone());
                tracing::info!(
                    size = format_args!("{}x{}", size[0], size[1]),
                    "DLSS-RR: unpacked G-buffer + SpecularHitDistance + SpecularMvec textures created (3x RGBA16F + R16F + RG16F)"
                );
                Some(arc)
            }
            Err(e) => {
                give_up(format!(
                    "unpacked G-buffer allocation {}x{} ({e})",
                    size[0], size[1]
                ));
                None
            }
        }
    }
}

/// Unpacked G-buffer resources ready for NGX `NVSDK_NGX_Feature_RayReconstruction`.
pub(crate) struct Unpacked {
    pub diffuse: *mut c_void,
    pub specular: *mut c_void,
    pub normal_roughness: *mut c_void,
    pub hit_distance: Option<*mut c_void>,
    pub spec_mvec: Option<*mut c_void>,
    _hold: Arc<UnpackTargets>,
}

/// Unpacks the title's G-buffer (`RT0..RT2`), `SpecularHitDistance` snapshot,
/// and analytic `GBuffer.SpecularMvec` on `list`, immediately before DLSS-RR evaluation.
pub(crate) fn unpack(
    list: &HostList,
    state: &mut crate::draw::State,
    vectors: This,
    depth: This,
    render: [u32; 2],
    mv_scale: [f32; 2],
    reset: bool,
    view: &CameraFrame,
) -> Option<Unpacked> {
    if GIVEN_UP.get().is_some() || render[0] == 0 || render[1] == 0 {
        return None;
    }
    let Ok(gbuffer) = super::capture::guides(render, vectors, depth) else {
        static SAID: AtomicBool = AtomicBool::new(false);
        if !SAID.swap(true, Relaxed) {
            tracing::debug!(
                "DLSS-RR: waiting for 6-MRT G-buffer matching (vectors, depth); using DLSS-SR meanwhile"
            );
        }
        return None;
    };
    let [t_rt0, t_rt1, t_rt2] = gbuffer.targets;
    let (Some(rt0), Some(rt1), Some(rt2), Some(depth_res), Some(mv_res)) = (
        crate::dlss::input_resource(list, t_rt0),
        crate::dlss::input_resource(list, t_rt1),
        crate::dlss::input_resource(list, t_rt2),
        crate::dlss::input_resource(list, depth),
        crate::dlss::input_resource(list, vectors),
    ) else {
        return None;
    };
    let host = crate::host::host()?;
    let pass = pass(&host.device)?;
    let targets = pass.targets(&host.device, render)?;
    let depth_size = unsafe { depth_res.GetDesc() };
    let motion_size = unsafe { mv_res.GetDesc() };
    if depth_size.Width < u64::from(render[0])
        || depth_size.Height < render[1]
        || motion_size.Width < u64::from(render[0])
        || motion_size.Height < render[1]
    {
        return None;
    }
    let hit_snap = take_hit_snap(vectors, depth);
    let has_hit = hit_snap.as_ref().is_some_and(|snap| {
        let desc = unsafe { snap.0.GetDesc() };
        desc.Width >= u64::from(render[0] / 2) && desc.Height >= render[1] / 2
    });
    let has_camera = view.inv_sx.is_finite()
        && view.inv_sy.is_finite()
        && view.near.is_finite()
        && view.far.is_finite()
        && view.far > view.near
        && view
            .cam_right
            .iter()
            .chain(&view.cam_up)
            .chain(&view.cam_back)
            .all(|v| v.is_finite());

    let prev_view = {
        let mut slot = PREV_VIEW.lock().unwrap_or_else(|e| e.into_inner());
        let frame = crate::frame::current();
        let prev = if reset { None } else { *slot };
        *slot = has_camera.then_some((frame, render, *view));
        prev.filter(|(seen, size, old)| {
            frame.checked_sub(*seen) == Some(1)
                && *size == render
                && old.depth_inverted == view.depth_inverted
        })
        .map(|(_, _, old)| old)
    };
    let depth_fmt = Some(depth_srv_format(depth_size.Format)?);
    let mv_fmt = mv_srv_format(motion_size.Format)?;
    let config = config::frame_settings().guides;
    let sx = if mv_scale[0].is_finite() && mv_scale[0] != 0.0 {
        mv_scale[0]
    } else {
        1.0
    };
    let sy = if mv_scale[1].is_finite() && mv_scale[1] != 0.0 {
        mv_scale[1]
    } else {
        1.0
    };
    let prev_m = prev_view.map(|pv| view.cam_rel_to_prev_clip(&pv));
    let has_spec_mv = config.specular_motion()
        && has_hit
        && has_camera
        && depth_fmt.is_some()
        && prev_m
            .as_ref()
            .is_some_and(|m| m.iter().flatten().all(|v| v.is_finite()));
    let pm = prev_m.unwrap_or([[0.0; 4]; 4]);

    let views = descriptor_heap(&host.device)?;
    let heap = views.0.as_ref()?;
    let cpu_start = unsafe { heap.GetCPUDescriptorHandleForHeapStart() }.ptr;
    let gpu_start = unsafe { heap.GetGPUDescriptorHandleForHeapStart() };
    let step = unsafe {
        host.device
            .GetDescriptorHandleIncrementSize(D3D12_DESCRIPTOR_HEAP_TYPE_CBV_SRV_UAV)
    };
    let cpu = |at: u32| D3D12_CPU_DESCRIPTOR_HANDLE {
        ptr: cpu_start + (at * step) as usize,
    };
    let srv_desc = |format: DXGI_FORMAT| D3D12_SHADER_RESOURCE_VIEW_DESC {
        Format: format,
        ViewDimension: D3D12_SRV_DIMENSION_TEXTURE2D,
        Shader4ComponentMapping: D3D12_DEFAULT_SHADER_4_COMPONENT_MAPPING,
        Anonymous: D3D12_SHADER_RESOURCE_VIEW_DESC_0 {
            Texture2D: D3D12_TEX2D_SRV {
                MostDetailedMip: 0,
                MipLevels: 1,
                ..Default::default()
            },
        },
    };
    let srv_unorm = srv_desc(DXGI_FORMAT_R8G8B8A8_UNORM);
    let read_as_srgb = unsafe { rt0.GetDesc().Format } == DXGI_FORMAT_R8G8B8A8_UNORM_SRGB;
    let srv_albedo = if read_as_srgb {
        srv_desc(DXGI_FORMAT_R8G8B8A8_UNORM_SRGB)
    } else {
        srv_unorm
    };
    let srv_rgba16f = srv_desc(DXGI_FORMAT_R16G16B16A16_FLOAT);
    let srv_depth = srv_desc(depth_fmt.unwrap_or(DXGI_FORMAT_R8G8B8A8_UNORM));
    let srv_mv = srv_desc(mv_fmt);
    let uav_desc = |format: DXGI_FORMAT| D3D12_UNORDERED_ACCESS_VIEW_DESC {
        Format: format,
        ViewDimension: D3D12_UAV_DIMENSION_TEXTURE2D,
        Anonymous: D3D12_UNORDERED_ACCESS_VIEW_DESC_0 {
            Texture2D: D3D12_TEX2D_UAV {
                MipSlice: 0,
                PlaneSlice: 0,
            },
        },
    };
    let uav_rgba16f = uav_desc(DXGI_FORMAT_R16G16B16A16_FLOAT);
    let uav_r16f = uav_desc(DXGI_FORMAT_R16_FLOAT);
    let uav_rg16f = uav_desc(DXGI_FORMAT_R16G16_FLOAT);
    let l = &list.list;
    crate::cardzones::own(list, "layer: DLSS-RR G-buffer unpack");
    let flags = u32::from(has_hit)
        | (u32::from(has_spec_mv) << 1)
        | (u32::from(has_camera) << 2)
        | (u32::from(view.depth_inverted) << 3)
        | (u32::from(depth_fmt.is_some()) << 4)
        | (u32::from(config.filter()) << 5)
        | (u32::from(config.environment_brdf()) << 6)
        | (u32::from(gbuffer.albedo_srgb && !read_as_srgb) << 7);
    let constants: [u32; 40] = [
        render[0],
        render[1],
        flags,
        0,
        sx.to_bits(),
        sy.to_bits(),
        (1.0f32 / sx).to_bits(),
        (1.0f32 / sy).to_bits(),
        view.near.to_bits(),
        view.far.to_bits(),
        view.inv_sx.to_bits(),
        view.inv_sy.to_bits(),
        view.cam_right[0].to_bits(),
        view.cam_right[1].to_bits(),
        view.cam_right[2].to_bits(),
        0,
        view.cam_up[0].to_bits(),
        view.cam_up[1].to_bits(),
        view.cam_up[2].to_bits(),
        0,
        view.cam_back[0].to_bits(),
        view.cam_back[1].to_bits(),
        view.cam_back[2].to_bits(),
        0,
        pm[0][0].to_bits(),
        pm[0][1].to_bits(),
        pm[0][2].to_bits(),
        pm[0][3].to_bits(),
        pm[1][0].to_bits(),
        pm[1][1].to_bits(),
        pm[1][2].to_bits(),
        pm[1][3].to_bits(),
        pm[2][0].to_bits(),
        pm[2][1].to_bits(),
        pm[2][2].to_bits(),
        pm[2][3].to_bits(),
        pm[3][0].to_bits(),
        pm[3][1].to_bits(),
        pm[3][2].to_bits(),
        pm[3][3].to_bits(),
    ];
    // SAFETY: an open host list; live title G-buffer, depth, and MV textures in
    // SHADER_RESOURCE, `hit_snap` (or `rt2`) in SRV state, and unpacked targets
    // transitioned around Dispatch.
    unsafe {
        host.device
            .CreateShaderResourceView(rt0, Some(&srv_albedo), cpu(0));
        host.device
            .CreateShaderResourceView(rt1, Some(&srv_unorm), cpu(1));
        host.device
            .CreateShaderResourceView(rt2, Some(&srv_unorm), cpu(2));
        if let Some(snap) = hit_snap.as_ref() {
            host.device
                .CreateShaderResourceView(&snap.0, Some(&srv_rgba16f), cpu(3));
        } else {
            host.device
                .CreateShaderResourceView(rt2, Some(&srv_unorm), cpu(3));
        }
        let depth_srv_res = if depth_fmt.is_some() { depth_res } else { rt2 };
        host.device
            .CreateShaderResourceView(depth_srv_res, Some(&srv_depth), cpu(4));
        host.device
            .CreateShaderResourceView(mv_res, Some(&srv_mv), cpu(5));
        host.device.CreateUnorderedAccessView(
            &targets.diffuse,
            None::<&ID3D12Resource>,
            Some(&uav_rgba16f),
            cpu(6),
        );
        host.device.CreateUnorderedAccessView(
            &targets.specular,
            None::<&ID3D12Resource>,
            Some(&uav_rgba16f),
            cpu(7),
        );
        host.device.CreateUnorderedAccessView(
            &targets.normal_roughness,
            None::<&ID3D12Resource>,
            Some(&uav_rgba16f),
            cpu(8),
        );
        host.device.CreateUnorderedAccessView(
            &targets.hit_distance,
            None::<&ID3D12Resource>,
            Some(&uav_r16f),
            cpu(9),
        );
        host.device.CreateUnorderedAccessView(
            &targets.spec_mvec,
            None::<&ID3D12Resource>,
            Some(&uav_rg16f),
            cpu(10),
        );
        l.ResourceBarrier(&[
            transition(
                &targets.diffuse,
                REST_STATE,
                D3D12_RESOURCE_STATE_UNORDERED_ACCESS,
            ),
            transition(
                &targets.specular,
                REST_STATE,
                D3D12_RESOURCE_STATE_UNORDERED_ACCESS,
            ),
            transition(
                &targets.normal_roughness,
                REST_STATE,
                D3D12_RESOURCE_STATE_UNORDERED_ACCESS,
            ),
            transition(
                &targets.hit_distance,
                REST_STATE,
                D3D12_RESOURCE_STATE_UNORDERED_ACCESS,
            ),
            transition(
                &targets.spec_mvec,
                REST_STATE,
                D3D12_RESOURCE_STATE_UNORDERED_ACCESS,
            ),
        ]);
        l.SetDescriptorHeaps(&[Some(heap.clone())]);
        l.SetComputeRootSignature(&pass.root);
        l.SetPipelineState(&pass.pipeline);
        l.SetComputeRoot32BitConstants(0, constants.len() as u32, constants.as_ptr().cast(), 0);
        l.SetComputeRootDescriptorTable(1, gpu_start);
        l.Dispatch(render[0].div_ceil(8), render[1].div_ceil(8), 1);
        l.ResourceBarrier(&[
            transition(
                &targets.diffuse,
                D3D12_RESOURCE_STATE_UNORDERED_ACCESS,
                REST_STATE,
            ),
            transition(
                &targets.specular,
                D3D12_RESOURCE_STATE_UNORDERED_ACCESS,
                REST_STATE,
            ),
            transition(
                &targets.normal_roughness,
                D3D12_RESOURCE_STATE_UNORDERED_ACCESS,
                REST_STATE,
            ),
            transition(
                &targets.hit_distance,
                D3D12_RESOURCE_STATE_UNORDERED_ACCESS,
                REST_STATE,
            ),
            transition(
                &targets.spec_mvec,
                D3D12_RESOURCE_STATE_UNORDERED_ACCESS,
                REST_STATE,
            ),
        ]);
    }
    if let Some(snap) = hit_snap {
        list.hold(Box::new(snap));
    }
    list.hold(Box::new(views));
    list.hold(Box::new(targets.clone()));
    state.after_foreign(list);
    if UNPACKED_COUNT.fetch_add(1, Relaxed) == 0 {
        tracing::info!(
            render = format_args!("{}x{}", render[0], render[1]),
            has_hit_distance = has_hit,
            has_spec_mvec = has_spec_mv,
            has_env_brdf = has_camera,
            "DLSS-RR: first G-buffer unpack pass recorded"
        );
    }
    if has_hit {
        static HIT_BOUND: AtomicBool = AtomicBool::new(false);
        if !HIT_BOUND.swap(true, Relaxed) {
            tracing::info!(
                render = format_args!("{}x{}", render[0], render[1]),
                "DLSS-RR: first SpecularHitDistance bound to NGX (5x5 filtered, roughness < 0.55)"
            );
        }
    }
    if has_spec_mv {
        static SMV_BOUND: AtomicBool = AtomicBool::new(false);
        if !SMV_BOUND.swap(true, Relaxed) {
            tracing::info!(
                render = format_args!("{}x{}", render[0], render[1]),
                "DLSS-RR: first analytic GBuffer.SpecularMvec bound to NGX"
            );
        }
    }
    Some(Unpacked {
        diffuse: targets.diffuse.as_raw(),
        specular: targets.specular.as_raw(),
        normal_roughness: targets.normal_roughness.as_raw(),
        hit_distance: has_hit.then(|| targets.hit_distance.as_raw()),
        spec_mvec: has_spec_mv.then(|| targets.spec_mvec.as_raw()),
        _hold: targets,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    /// The shader's normal decode, in Rust.
    fn oct24(t: [f32; 4]) -> [f32; 3] {
        let byte = |v: f32| (v.clamp(0.0, 1.0) * 255.0).round() as u32;
        let (b0, b1, b2) = (byte(t[1]), byte(t[2]), byte(t[3]));
        let u = b0 | ((b1 & 15) << 8);
        let v = (b1 >> 4) | (b2 << 4);
        let (mut x, mut y) = (
            u as f32 * (2.0 / 4095.0) - 1.0,
            v as f32 * (2.0 / 4095.0) - 1.0,
        );
        let z = 1.0 - x.abs() - y.abs();
        let f = (-z).clamp(0.0, 1.0);
        x += if x >= 0.0 { -f } else { f };
        y += if y >= 0.0 { -f } else { f };
        let l = (x * x + y * y + z * z).sqrt();
        [x / l, y / l, z / l]
    }

    /// The shader's specular decode of one channel.
    fn specular(t: f32) -> f32 {
        let t = t.clamp(0.0, 1.0);
        let a = 1.0 - t * t;
        1.0 - a * a
    }

    /// The title's encoding of a unit normal: octahedral, 12 bits an axis
    /// (`2047.5 * o + 2047.5`, truncated), as UNORM green, blue, alpha.
    fn title_oct24(n: [f32; 3]) -> [f32; 4] {
        let l1 = n[0].abs() + n[1].abs() + n[2].abs();
        let (x, y, z) = (n[0] / l1, n[1] / l1, n[2] / l1);
        let sign = |v: f32| if v >= 0.0 { 1.0 } else { -1.0 };
        let (ox, oy) = if z >= 0.0 {
            (x, y)
        } else {
            ((1.0 - y.abs()) * sign(x), (1.0 - x.abs()) * sign(y))
        };
        let bits = (2047.5 * ox + 2047.5) as u32 | ((2047.5 * oy + 2047.5) as u32) << 12;
        let byte = |shift: u32| ((bits >> shift) & 255) as f32 / 255.0;
        [0.0, byte(0), byte(8), byte(16)]
    }

    #[test]
    fn the_title_normals_come_back() {
        let n = 4000;
        let mut worst = 0.0f32;
        for i in 0..n {
            let z = 1.0 - 2.0 * (i as f32 + 0.5) / n as f32;
            let r = (1.0 - z * z).sqrt();
            let phi = i as f32 * 2.399_963;
            let d = [r * phi.cos(), r * phi.sin(), z];
            let back = oct24(title_oct24(d));
            let dot = (d[0] * back[0] + d[1] * back[1] + d[2] * back[2]).clamp(-1.0, 1.0);
            worst = worst.max(dot.acos());
        }
        // 12 bits an axis, truncated: within a fifth of a degree.
        assert!(worst < 0.003, "worst {worst} rad");
        assert!(oct24(title_oct24([0.0, 0.0, 1.0]))[2] > 0.9999);
        assert!(oct24(title_oct24([0.0, 0.0, -1.0]))[2] < -0.9999);
        // A cleared target decodes to a unit normal (straight down).
        assert!(oct24([0.0; 4])[2] < -0.9999);
    }

    #[test]
    fn specular_albedo_comes_back() {
        for i in 0..=100 {
            let f0 = i as f32 / 100.0;
            let stored = (1.0 - (1.0 - f0).sqrt()).sqrt();
            assert!((specular(stored) - f0).abs() < 1e-5, "{f0}");
        }
    }

    #[test]
    fn unpack_hlsl_compiles_as_cs_5_1() {
        use windows::core::s;
        let bytecode = crate::host::compile(UNPACK_HLSL, s!("main"), s!("cs_5_1"))
            .expect("DLSS-RR UNPACK_HLSL failed to compile with D3DCompile");
        assert!(!bytecode.is_empty());
    }
}
