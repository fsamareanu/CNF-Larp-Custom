//! Experimental denoiser controls for Ray Reconstruction.
use std::sync::atomic::{AtomicU64, Ordering::Relaxed};
use std::sync::{Arc, Mutex};
use windows::Win32::Graphics::Direct3D12::*;
use windows::core::Interface;

use crate::host::HostList;
use crate::pipeline::host::{HostPipeline, Stage};

const TEMPORAL: &str = "71883e40620a567a";
const NEVER: u64 = u64::MAX;
static LAST_RR: AtomicU64 = AtomicU64::new(NEVER);
static ALTERED: AtomicU64 = AtomicU64::new(NEVER);

pub(super) fn reset() {
    LAST_RR.store(NEVER, Relaxed);
}
pub(crate) fn evaluated(ok: bool) {
    LAST_RR.store(if ok { crate::frame::current() } else { NEVER }, Relaxed);
}

/// A downgraded frame cannot go through SR with its stock denoisers missing.
pub(crate) fn stock_input() -> bool {
    ALTERED.load(Relaxed) != crate::frame::current()
}

fn armed(frame: u64, last: u64) -> bool {
    last != NEVER && frame.saturating_sub(last) <= 1
}

pub(crate) enum Choice {
    Stock,
    Bypass,
    Variant(Arc<Specialized>),
}

pub(crate) fn choose(pipeline: &HostPipeline) -> Choice {
    if !super::capture::watching() || !armed(crate::frame::current(), LAST_RR.load(Relaxed)) {
        return Choice::Stock;
    }
    let Some(stage) = pipeline.stages.first().filter(|_| pipeline.compute) else {
        return Choice::Stock;
    };
    let hash = stage.shader.hash.as_str();
    if !matches!(
        hash,
        TEMPORAL | "0ea6fac38d096770" | "dce085c07b9414b6" | "6fad2980c2774c90"
    ) {
        return Choice::Stock;
    }
    let settings = super::config::frame_settings();
    let (history, shadow, blur) = (settings.history, settings.shadow, settings.post_blur);
    if (!shadow && hash == "0ea6fac38d096770")
        || (!blur && matches!(hash, "dce085c07b9414b6" | "6fad2980c2774c90"))
    {
        mark();
        return Choice::Bypass;
    }
    if history < 100 && hash == TEMPORAL {
        if let Some(pso) = specialized(pipeline, stage, history) {
            return Choice::Variant(pso);
        }
    }
    Choice::Stock
}

fn mark() {
    ALTERED.store(crate::frame::current(), Relaxed);
}

pub(crate) struct Specialized {
    // Keep the identity alive even after the source pipeline is dropped.
    _root: ID3D12RootSignature,
    pso: ID3D12PipelineState,
}
// SAFETY: D3D12 objects are free-threaded.
unsafe impl Send for Specialized {}
unsafe impl Sync for Specialized {}
impl Specialized {
    pub(crate) fn bind(self: Arc<Self>, list: &HostList) {
        // SAFETY: a live compute list, with bindings for the identical root.
        unsafe {
            list.list.SetPipelineState(&self.pso);
        }
        list.hold(Box::new(self));
        mark();
    }
}

struct Cached {
    root: ID3D12RootSignature,
    history: u32,
    pso: Option<Arc<Specialized>>,
}
// SAFETY: D3D12 root signatures are free-threaded.
unsafe impl Send for Cached {}
static VARIANTS: Mutex<Vec<Cached>> = Mutex::new(Vec::new());

fn specialized(pipeline: &HostPipeline, stage: &Stage, history: u32) -> Option<Arc<Specialized>> {
    if stage.translated().replaced {
        return None;
    }
    let mut cache = VARIANTS.lock().unwrap_or_else(|e| e.into_inner());
    if let Some(entry) = cache
        .iter()
        .find(|v| v.root.as_raw() == pipeline.root.as_raw() && v.history == history)
    {
        return entry.pso.clone();
    }
    let pso = (|| {
        let host = crate::host::host()?;
        let alt = stage.shader.rr_history(history as f32 / 100.0)?;
        let base = &stage.translated().host;
        if alt.stage != base.stage
            || alt.user_data != base.user_data
            || alt.static_samplers != base.static_samplers
            || alt.root_cbvs != base.root_cbvs
            || alt.root_srvs != base.root_srvs
            || alt.root_uavs != base.root_uavs
            || alt.root_indexed_views != base.root_indexed_views
            || alt.half_views != base.half_views
        {
            tracing::warn!(
                history,
                "DLSS-RR: reflection variant changed resource bindings; keeping the stock shader"
            );
            return None;
        }
        let desc = D3D12_COMPUTE_PIPELINE_STATE_DESC {
            pRootSignature: unsafe { std::mem::transmute_copy(&pipeline.root) },
            CS: D3D12_SHADER_BYTECODE {
                pShaderBytecode: alt.dxil.as_ptr().cast(),
                BytecodeLength: alt.dxil.len(),
            },
            ..Default::default()
        };
        let pso = unsafe { host.device.CreateComputePipelineState(&desc) }.ok()?;
        tracing::info!(history, "DLSS-RR: compiled a reflection history variant");
        Some(Arc::new(Specialized {
            _root: pipeline.root.clone(),
            pso,
        }))
    })();
    if cache.len() >= 16 {
        cache.remove(0);
    }
    cache.push(Cached {
        root: pipeline.root.clone(),
        history,
        pso: pso.clone(),
    });
    pso
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn bypass_requires_recent_successful_rr() {
        assert!(!armed(2, NEVER));
        assert!(!armed(11, 9));
        assert!(armed(11, 10));
    }
}
