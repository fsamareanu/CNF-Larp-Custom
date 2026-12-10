# Runtime configuration audit

## 1.3.0-4

The [1.3.0-4 source review](Larp-1.3.0-4-Review.md) describes the minimal stack and its [sample launcher](../samples/launch.ps1). For other supported switches, consult the environment-variable guide in the pinned upstream source. The remaining sections here describe older snapshots.

- `LARP_CULL_FIRST=1` waits for the title's recognized culling pipelines and protects them from `LARP_SKIP_PIPELINES`. The default is off. Enable it before launch when testing objects that blink or disappear. Expect a potential first-use wait with cold caches. It does not change shader translation or pipeline blob identity.
- `LARP_INFLATE=libdeflate` selects the libdeflate 1.27 whole-buffer zlib decoder for DirectStorage. Unset uses the existing zlib-rs path. If libdeflate cannot decode a request, CNF retries it through zlib-rs. Restart to change decoders. No shader cache change is needed.
- `LARP_TEX_AHEAD=1` creates the upload destination when a storage read lands, ahead of graphics submission. The default is off. This can reduce submission-lock work while moving allocation cost to the storage completion thread.

### Compute barriers, fence waits, and direct object uploads

The sample enables this block explicitly. All changes take effect on restart. #4477 is default-on for the supported title build, with `0` or `off` restoring the original wait. The five RC4 switches default off when unset.

| Switch | Effect and interaction |
| --- | --- |
| `LARP_COMPUTE_CHAIN=1` | Narrows eligible global waits within a compute-only chain. Accepts `1` or `on`. |
| `LARP_COMPUTE_CHAIN_TEX=1` | Enables the global chain and eligible texture-bound waits. Turn both chain switches off to compare without narrowing. Accepts `1` or `on`. |
| `LARP_BARRIER_COALESCE=1` | Combines adjacent compatible title barriers and flushes them before dependent operations. This is separate from `LARP_COALESCE_SENDS`, which batches graphics helper submissions. Accepts `1` or `on`. |
| `LARP_SYNC_AFTER_COMPUTE=1` | Narrows eligible shading waits before compute dispatch and restores the graphics-side wait before graphics work. It can buffer eligible barriers with `LARP_BARRIER_COALESCE` off. Accepts `1` or `on`. |
| `LARP_OBJECT_DIRECT=1` | Uses supported Windows GPU upload heaps for idle buffer objects and keeps staging for contention, pending copies, or in-flight GPU work. `LARP_CARD_MAP=off` or `cvv` blocks this path. `LARP_FEED_DIRECT` handles the separate fed graphics heap, and `LARP_TEX_AHEAD` handles streamed textures. Accepts `1`, `on`, `true`, or `yes`. |
| `LARP_OPT_FENCE_WAIT=1` | Runs the supported title wait with a short spin followed by `WaitOnAddress`. Unsupported waits use the title's original routine. Use `0` for an A/B comparison. |

There are no required changes to `LARP_SUBMIT_AHEAD`, `LARP_SPLIT_LATE_SUBMISSIONS`, `LARP_COALESCE_SENDS`, `LARP_FP16_FULL`, or `options.ini`. Compare one change at a time with these held fixed. Submission switches can affect CPU timing and the amount of time the GPU is idle, which affects how often object writes can bypass staging. The six candidates do not change the shader translator, replacement shader sources, or pipeline blob identity code. [DILIH RC4](https://github.com/RicerBoy/DropItLikeItsHot/tree/playtest) · [#4477](https://github.com/larpcity/larp/pull/4477)

### Existing runtime controls

- The sample keeps its upstream-supported staging, wait budget, HDR, and retention choices. It omits retired controls such as `LARP_PRESENT_WAIT`, `LARP_TRANSLATION_CACHE_MB`, and `LARP_PIPELINE_WAIT_MULTI_DROP`.
- The restored DILIH scheduler defaults to `LARP_DSTORAGE_ORDER=oldest` and `LARP_DSTORAGE_WAKE=one`. These start the oldest batch within each request priority and wake at most one worker per newly queued read. Use `fair` for the original within-priority policy or `all` to wake all waiting workers. Both are read at startup. The sample lists these overrides as comments. The priority and cache-store fixes add no switches.
- [#1049](https://github.com/larpcity/larp/pull/1049) is off by default. To test it, set `LARP_PSO_LOOKAHEAD=1` with `LARP_KEEP_DRAWN_PIPELINES=0`. Full graphics residency or an offline preload run also prevents the worker from starting. A first run can collect rankings in `pso-first-use-v1.txt`. Subsequent runs can prepare up to 1,536 ranked graphics pipelines on a low-priority worker, with replay paused below 4 GiB of Windows commit headroom. The current warm manifest treats changing the lookahead flag as an identity change.
- `LARP_SUBMIT_AHEAD=1` opts into the DILIH CPU submission worker on restart. Unset or `0` uses the existing submission path. The option requires late submission, so `LARP_GPU_TIMING=1` keeps the existing path. Set `LARP_SUBMIT_AHEAD_LOGGING_ENABLE=1` before starting LARP to report the worker’s `requests` and `command_lists` at most once per minute. Unset or `0` skips list counting and clock checks. Toggling logging keeps warm-manifest reuse on the same executable. These count CPU submission work, including lists staged behind waits. GPU completion is governed by the existing fences and settling. Keep the other settings fixed when comparing the two modes. [DILIH submission source](https://github.com/RicerBoy/DropItLikeItsHot/blob/72202dc38e2975e9b0fc1be72680c94d89a34af5/crates/larp-gpu/src/submitahead.rs)
- `LARP_FEED_DIRECT=1` opts into writing dirty fed-heap blocks through a worker and flushing pending blocks before GPU submission. It is read at startup and also accepts `on`, `true`, and `yes`. It uses D3D12 GPU upload heaps on Windows 11 24H2+ with Resizable BAR and falls back to staged copies when the heap or mapping is unavailable. Test with `LARP_SUBMIT_AHEAD` off first to isolate any change in frame time or GPU-memory ownership warnings. [#1931](https://github.com/larpcity/larp/pull/1931)
- `LARP_FP16_FULL=1` opts into native FP16 shader lowering for supported operations when the D3D12 adapter reports native 16-bit shader operations. Unset or `0` keeps it off. The effective state is part of both shader and pipeline cache identity. Use separately warmed caches for comparison. [#3600](https://github.com/larpcity/larp/pull/3600)
- #1509 uses the default shader optimization mask. #3458 and its bounds fix apply automatically to eligible constant reads. #3899 preserves warmup hints when eligible runtime folders move. These three integrations add no settings. Expect fresh shader and pipeline compilation for the changed translation and root-signature code. [#1509](https://github.com/larpcity/larp/pull/1509) · [#3458](https://github.com/larpcity/larp/pull/3458) · [#3899](https://github.com/larpcity/larp/pull/3899)
- The sample’s **Frame pacing improvements** block enables `LARP_SPLIT_LATE_SUBMISSIONS=1` for #3326 and `LARP_COALESCE_SENDS=1` for #2581. Both are off when unset or `0` and require a restart. Split submissions overlap preparation and execution at safe title-list boundaries, including on the submit-ahead worker. Coalescing batches graphics helper lists before their dependent work. Present-copy uploads retain immediate ordering. #5104 reclaims finished allocators and shadows automatically.
- The sample selects `LARP_FRAME_GENERATOR=skodar` and `LARP_FRAME_GENERATION=2x`. Skodar needs RTX 40/50 and the Streamline runtime in the existing `LARP_STREAMLINE_DIR` or `bin/streamline`. The generator is selected at startup. Use `dlss` with the existing `LARP_FG_BACKEND=streamline` to compare against the regular Streamline path, or set the multiplier to `off` for a submission-only comparison. [#4856](https://github.com/larpcity/larp/pull/4856)
- Streamline uses the title camera by default. Use the commented `LARP_SLFG_NO_CAMERA=1` entry only to diagnose camera-related frame generation.
- `LARP_SETTLE_AT_PRESENT` defaults off on all hardware. Enable it with `1` to wait for outstanding GPU submissions at each present while preserving late submission within the frame. It may reduce black texture flicker on Windows NVIDIA at a throughput cost. An unset value or `0` preserves cross-frame overlap. The sample leaves it commented out. The change applies on restart and preserves warm-manifest reuse. For a direct comparison, keep `LARP_GPU_TIMING` off and look for `late submission: every flight is settled at each present (LARP_SETTLE_AT_PRESENT)` in the log. [#2665](https://github.com/larpcity/larp/pull/2665)
- The v1.3.1 base can auto-load an installed MFG Unlocker. The sample sets `LARP_MFG_UNLOCKER=0` unless its existing opt-in is enabled. See [upstream's frame-generation guide](https://github.com/larpcity/larp/blob/3c47b30bcefad3866e7e940af85f06a9c01335ea/docs/frame-generation.md) for the OptiScaler interactions.
- The DLSS Super Resolution preset stays at M by default. Use F10 **DLSS SR preset** to switch live, including the fallback under DLSS-RR. Auto asks K for DLAA, Ultra Quality, Quality and Balanced, M for Performance, and L for Ultra Performance. NGX Default asks the loaded DLL to select its preset. An explicit `LARP_DLSS_PRESET` in the launcher takes priority and takes effect on restart. It accepts `auto`, `default`, `A`–`O` or `0`–`15`. Changing the preset preserves warm-manifest reuse. [#3142](https://github.com/larpcity/larp/pull/3142) · [#3452](https://github.com/larpcity/larp/pull/3452) · [#4517](https://github.com/larpcity/larp/pull/4517)
- Ultra Quality keeps the 0.77 render-scale setting and uses NGX Quality (2) on the current branch. The trial mapping to NGX Ultra Quality (4) returned `UnsupportedParameter` on the tested DLSS runtime. Native retains NGX DLAA (5). No launcher override is needed. [#4517](https://github.com/larpcity/larp/pull/4517)
- Select `dlss-rr` in F10 for Ray Reconstruction. Its Super Resolution fallback preset remains visible under RR. DLSS 5 Neural Rendering is separate. Select it in F10 or enable `LARP_DLSS_NR=1` after installing the verified DLL. The Medium F9 overlay's Picture section shows NR statistics. The Large overlay marks active NR next to the upscaler.

### NVIDIA DXCache profile

[#4660](https://github.com/larpcity/larp/pull/4660) adds Windows-only NVIDIA profile controls to `larp.exe nv-profile`. Running it without write options reports the effective profile and cache settings. Write options require Administrator access and take effect on the next launch. The sample launcher keeps the driver defaults unless a profile has been configured separately.

- `--isolate-dxcache` uses `nv-dxcache` under LARP's configured cache directory. `--dxcache-dir <DIR>` selects an absolute local directory. Choose one path option.
- `--dxcache-mb <MB|unlimited>` accepts `4096` through `1048576` MiB or `unlimited`. Without that argument, the existing cap is kept.
- `--mb <MB>` continues to set the shader heap independently. `--exe <EXE>` can be repeated to report or assign application mappings. `--allow-existing-profile` permits writes to existing non-LARP profiles, which can affect their other applications. `--remove` removes the entire LARP profile, including its shader heap and DXCache settings.

Reviewed the integrated source `da077bd4f00dd57a4bb3f1d7a330690d910f05d1` against the preceding validated source `e3b07f832e8426133dc32516c90bb5a80467ba14`, the [sample launcher](../samples/launch.ps1) and [sample options](../samples/options.ini). The [custom environment appendix](Environment-Variables.md) is a separate input to historical source replay. This audit and the sample comments document newer behavior without changing the historical source trees.

## 1.3.0-2 changes

- Streamline frame generation uses the title camera by default. LARP_SLFG_CLIP_MATRICES=1 stays in the sample for compatibility with older builds. Explicit 0/off/false/no requests vector-only operation, and LARP_SLFG_NO_CAMERA=1 takes precedence. The older defaults described below apply to the earlier audited snapshot.
- PR #1983 now keeps pipeline compilation and the pipeline blob writer unpinned and drops the background EcoQoS throttle. Automatic isolation applies only to the reaper and DirectStorage store worker on eligible Intel hybrid CPUs. The sample keeps the accepted off/default settings and documents the existing free opt-out.
- The refreshed #759 keeps the hardware probe and the default optimization mask (1151). Leave LARP_HOST_NATIVE16 and LARP_SHADER_OPT unset in normal play.
- Upstream warning #4414 diagnoses an explicitly low stream budget. The default streaming budget and existing DirectStorage and heap controls remain appropriate for the 32 GB profile.

## Reference profile

- RTX 4090 and i9-13900K: retain the approved HDR, Streamline, external MFG, DirectStorage staging, wait, residency, audio and CPU settings from the sample. Keep the 30 FPS base cap and default streaming budget. The sample explicitly retains `LARP_BG_CORES=free`.
- Leave `LARP_SHADER_OPT` and `LARP_SHADER_REPLACE` implicit. The default shader mask includes native FP16. The runtime handles GPU and CPU capability checks. `LARP_ASYNC_SUBMIT` and `LARP_EARLY_COPY_FLUSH` remain documented for snapshots that include #1959.
- Leave quad prewarm, PIX and GPU timing unset for normal play. Change one diagnostic switch at a time. GPU timing and PIX forwarding can affect submission timing, so use ordinary settings for comparative gameplay benchmarks.
- Keep the sample's `LARP_TRANSLATION_CACHE_MB=0` for this 32 GB PC. Use `512` only for a controlled comparison and keep the other launch settings fixed.
- Keep `LARP_SLFG_CLIP_MATRICES=1` for the sample's Streamline frame-generation profile. The enabled path passes the title's camera projection, position, axes and clip-space transforms between frames alongside motion vectors. The executable defaults to a projection with identity clip-history transforms and relies on the motion vectors for camera movement. The switch accepts `1`, `on` and `true`, ignoring case and surrounding whitespace. Set `0` and restart for a controlled comparison. Native NGX already uses the title's matrices independently of this setting.

## DILIH 1.2.4 and NVIDIA shader controls

- `LARP_DSTORAGE_ORDER` defaults to `oldest`, and `fair` restores the previous policy within each priority. `LARP_DSTORAGE_WAKE` defaults to `one`, and `all` restores wake-all behavior. Keep `LARP_DSTORAGE_STAGING_MB=256` when comparing the schedulers.
- Upstream #3951 gives concurrent reads separate cached archive handles on volumes Windows reports as having no seek penalty. Seeking drives, unknown volume types and failed handle reopens keep the original single-handle path. Worker scheduling and staging controls continue to apply. No launcher override is needed for #3951.
- `LARP_HEAP_AHEAD` is off by default in this port. Use `report` for allocation counters or `1` to enable preallocation. `LARP_HEAP_AHEAD_UPLOAD_MB` sets the upload-heap retention bound in MiB (default 1024, clamped to 256–8192). `LARP_HEAP_AHEAD_UPLOAD_HEAPS` sets the startup stock (default 4, capped at 64). Compare long-session RAM, commit and VRAM before leaving preallocation enabled.
- #2811 applies its dynamic user-data row calculation automatically for NVIDIA graphics shaders. It has no launcher override, and shader cache identity incorporates the hardware gate.

## Integrated performance changes

| Integration | Enablement and trade-off |
| --- | --- |
| #1025 | Always enabled. Resource refresh uses scoped eviction and fewer allocations. There is no launcher, CLI or F10 switch. Windows gameplay gains remain unmeasured. |
| #759 | Enabled by default on hosts that report native SM 6.2 16-bit operations through D3D12 OPTIONS4, for eligible shader operations. Unsupported hardware and operations use the existing lowering path. `LARP_SHADER_OPT` accepts a trimmed unsigned decimal or `0x` hexadecimal mask. Unset or invalid input uses `1151` (`0x47f`). Bit `1024` enables native FP16. An explicit mask of `1024` alone disables the other default bits. For a controlled FP16 comparison, `127` preserves those other bits and clears FP16. Shader cache identity includes the mask and host capability, so a comparison can incur cold shader or PSO work. The selected PR revision added LARP_HOST_NATIVE16. Leave it unset to follow a positive device probe, or use 0 to disable native FP16 at the device gate. An explicit 1 cannot override a negative device probe. Offline translation without a device probe requires explicit opt-in. |
| #2264 | Runtime detection selects AVX2 and FMA on supported x86-64 CPUs, including the i9-13900K. Otherwise the same DSP uses the scalar path. No switch is needed. The optimization affects active convolution, so its microbenchmark is not an FPS prediction. |
| #2999 | Automatic. Readback and shared backing heaps use 32 MiB; card and upload backing heaps stay at 128 MiB. No new launcher setting. |
| #2843 | Automatic for Windows pipeline startup. A bounded cold-compilation gate is separate from the warm manifest and disk index. The index is released after startup. No new launcher setting. |
| #2016 | `LARP_TRANSLATION_CACHE_MB` is read once per process. A positive unsigned decimal value is a MiB target for cached translated DXIL. Unset, `0`, or invalid input leaves normal retention unbounded. The sample explicitly selects `0`. Only unleased translations are evictable, so live leases may exceed a positive target. Shader containers, the disk shader cache and driver PSO blobs have separate lifetimes. Windows commitment-limit recovery can evict eligible translations and retry certain allocations once regardless of the configured target. |

The 0 run peaked at 10,844 MB of sampled private working set, compared with 12,544 MB at 512 MiB. It logged three gameplay windows with a present gap of at least 100 ms out of 88, compared with five out of 77. The runs used the same executable but had different frame-generation timing and did not measure system commit at peak memory. Treat the result as an observation from those runs. For a controlled comparison, restart between settings and use the same warmed route, fixed frame-generation state, and Windows memory counters.

## New and modified upstream controls

| Control | Source-verified behavior |
| --- | --- |
| `LARP_QUAD_PREWARM` | Off by default. Only trimmed `1` enables it. Prewarms eligible depth-tested triangle quad variants in startup and world-load paths. More variants can increase compile work, RAM and Windows commit. Residency is subject to the existing headroom guard. It can reduce first-use fallback or draw-thread waits with `LARP_QUAD_VARIANT_WAIT=1`. |
| `LARP_PSO_DEFER_UNUSED_COMPUTE` | Off by default. Only trimmed `1` enables it. Records compute dispatch history, then defers startup compute pipelines that are absent from a nonempty history. Deferred work runs behind the normal queue on at most a quarter of the existing workers (minimum one). A dispatch promotes queued deferred work to the front. The first run without history and explicit preload still compile the full startup set. Possible tradeoff on the RTX 4090 / i9-13900K is a shorter cold startup with preserved history and a first-use wait in gameplay. Leave off for the baseline comparison. |
| `LARP_GPU_TIMING` | Off by default. On disables late submission even in release builds. Diagnostics builds additionally time individual lists. Explicit off words now preserve late submission. Useful for isolating a queue fault. |
| `LARP_PIX` | Off by default. On requests the installed Microsoft PIX capture DLLs before device creation. GPU capture uses a separate compiled PSO cache scope. Leave off for normal runs. |
| `LARP_PIX_MARKERS` | Unset, empty or invalid input follows automatic mode. Auto forwards when PIX is attached. `1`, `on`, `true`, `yes` force forwarding. `log` logs names without forwarding, `all` logs and forwards, and `0`, `off`, `false`, `no` disable markers even when attached. Case and surrounding whitespace are ignored. Queue forwarding waits for earlier async operations before emitting a marker. |
| `LARP_ASYNC_SUBMIT`, `LARP_EARLY_COPY_FLUSH` | Historical controls from #1959, omitted from the current source. In snapshots containing that PR, both default on and each accepts trimmed `0` or `off` to disable. The async FIFO worker additionally requires late submission. Early copy-fence signaling is a separate control. |
| `LARP_SHADER_REPLACE` | Default uses the installed replacement folder. A trimmed nonempty path selects another folder. `0`, `off` or `none` disables replacements and uses translated shaders for diagnosis. A different folder or disabling replacements can change visuals and performance. |
| `LARP_D3D12_DRED`, `LARP_NAME_OBJECTS`, `LARP_CAPTURE_WORLD`, `LARP_DUMP_TARGETS`, `LARP_RT_WHOLE` | These now honor explicit off words. DRED also enables object naming. Use `1` for DRED; the old `markers` value is now an unrecognized on value and warns. World captures require `LARP_CAPTURE`; render-target dumping additionally requires the diagnostics build and capture frame selection. Whole RT buffers are a capture workaround on tiled-resource hosts and can change memory use. |
| `LARP_ALLOW_NO_RT` | Off by default. Hosts without DXR normally stop during device setup. `1` permits an unsupported diagnostic run without host ray tracing and can stall or crash in 3D scenes. DXR 1.0 is accepted with a warning and runs without host ray tracing. |
| `LARP_BG_CORES` | Auto selects strictly lower-efficiency-class cores when the allowed topology has at least ten P-threads and two E-threads. `free`, `0` and `off` disable this isolation. The sample already sets `free`. This placement applies to selected background workers, including DirectStorage, and is separate from XMA priority. |
| `nv-profile --remove` | Now rejects `--mb` and `--exe` in the same invocation. The launcher's `run`, `--execute`, `--console` and `--stream-budget` use is unchanged. The sample options remain `frame_rate = 30` and `stream_budget = default`. |

For controls backed by the shared on/off parser, `1`, `on`, `true` and `yes` turn them on. Unset, empty, `0`, `off`, `false` and `no` turn them off. Other nonempty values warn and turn the control on. Use the table's specific value rules for controls with their own parsers.

## Issue #433 present wait

`LARP_PRESENT_WAIT` is off when unset. Only the trimmed value `1` turns it on, and it is read once per process. It waits for an eligible nonzero ahead-present submission when frame generation is off or is using Streamline. This can reduce overlap and throughput. Compare with the same frame-generation backend and multiplier. The sample launcher explicitly enables this workaround. Comment out the assignment to compare with the executable default.

## Selected DILIH 1.2.3 controls

| Switch | Integrated policy |
| --- | --- |
| `LARP_SHADER_SAVE_ONLY` | Optional comma-separated 16-digit shader hashes. Trims entries and compares case-insensitively when `LARP_SHADER_SAVE` names a folder. The deferred-lighting mask applies to one shader only. Keep the normal optimization mask implicit. |
| `LARP_RECORD_SIDE`, `LARP_RECORD_SIDE_PARTS` | Default `1` with `priority`. Adjusts recognized render and recording threads without changing their placement. Use `0` to isolate the policy. No reserve or bulk-worker placement is enabled by the port. |
| `LARP_PRIORITY_BOOST` | Defaults to `keep`; retains Windows wake-up boosts for this process. `0` passes the title request through. |
| `LARP_DENORMALS` | Defaults to `flush` for title/decoder code. `keep`, `0` or `off` retain the host FP mode. |
| `LARP_COPY_SLABS` | Defaults to `1`. `0` or `off` bypasses slab allocation, `report` counts conventional creates, `verify` samples copy validation. Optional stock limits `LARP_COPY_SLABS_MB` (256 MiB) and `LARP_COPY_SLABS_CARD_MB` (1024 MiB) each clamp to 16–4096 MiB. Leave `LARP_COPY_SLABS_MEM` implicit for PC memory. |
| `LARP_ONE_MAKER` | Defaults to `1` and independently supports `0`/`off` and `report`. In live mode duplicate requests wait up to 200 ms, then retry or use the fallback. |
| `LARP_BUFFER_AHEAD` | Off by default. `report` observes view-to-draw lead time; `1`/ `on` schedules ahead. Defaults are 32 MiB and 32 requests per frame (`LARP_BUFFER_AHEAD_FRAME_MB` and `LARP_BUFFER_AHEAD_FRAME_N`), 128 MiB idle (`LARP_BUFFER_AHEAD_IDLE_MB`) and 5 ms report lead (`LARP_BUFFER_AHEAD_LEAD_MS`). Test independently. |
| `LARP_WC_KEEP`, `LARP_WC_KEEP_MB` | WC reuse is default enabled at 64 MiB. The configured budget is capped at 64 MiB. `0`/ `off` or a zero budget disables reuse. |
| `LARP_MEMORY_SAVER` | Defaults to `auto` on hosts with up to 32 GiB installed RAM. `on`/`1` always uses sooner idle-copy release; `off`/`0` uses stock timeouts. No change to the existing low-RAM floor. |

## Approved optional DLSS neural rendering (#3157; pending integration validation)

`dlss_nr` defaults to off. `LARP_DLSS_NR` enables NR; `LARP_DLSS_NR_PATH` points to the user-supplied runtime. Both must remain runtime-only for warm pipeline identity. Tuning is through `dlss5.ini` and F10; F11 toggles only when NR is loaded. Ada/RTX 4090 uses the unofficial openNR compatibility path, not official RTX 50 NGX NR. The user approved enabling NR in the sample and specifying the local runtime DLL path. No third-party DLL is bundled or downloaded; the existing SHA-256 guard remains required. Preserve RR and Streamline frame-generation settings; test the disabled path first. #1432 and #2811 require no new runtime variables.

The approved GreedTV92 wheelchair port adds no setting: it retains the existing build and keyboard-driving gates and reports a tagged wheelchair driver as a passenger. Normal controls remain unchanged. Pending Windows validation.

## Canonical audio replacement (#1955)

Fresh attempts use #1955 only, not #763 or #1143. Default FTZ/DAZ is enabled; `LARP_DENORMALS=keep` is the upstream comparison opt-out. Existing DILIH placement/denormal policy must be reconciled on replay rather than duplicating thread wrappers. The sample retains default-on FTZ/DAZ; no installed launcher change. Validate the combined accepted values and context teardown before deployment.

## Pipeline wait policy (#1642/#1643)

#1074 and #1049 are omitted from fresh builds. `LARP_PIPELINE_WAIT_MS` is 8 ms in the updated sample, matching the author-reported combined #1642/#1643 test profile. `LARP_PIPELINE_WAIT_MULTI_DROP` remains supported by #1643, default off, and only permits repeated cross-frame drops for non-lasting mesh pipelines with a positive wait budget. The user explicitly enabled `1` in the sample. Non-mesh and lasting pipelines retain later-frame blocking protection. Check the installed launcher separately for obsolete #1049 controls; do not modify it automatically.

## User-approved runtime profile — December 8

Weather #209 defaults on for the matching title hash; sample `LARP_WEATHER_FIX=1` explicitly enables it; 0 disables. The sample enables mesh-only multi-drop and uses the author-tested 8 ms wait budget. #1558 reactive mask is explicitly enabled (disable if shimmer); existing clip matrix override stays on. #1964 defaults to the NVIDIA Wave32 gate. The sample documents `LARP_B8F3F797_REPLACE=auto` as a commented override. #3157 enables NR and points to the existing `LARP_DLSS_PATH` (`<package>/bin/dlss`), with the distinct filename `nvngx_dlssnr.dll`; supply a verified openNR compat-fp16-310.9.16 DLL separately for RTX 4090. No bypass of hash validation. NR tuning uses `dlss5.ini`/F10; upstream defaults B, natural, local tone 0, mix 0.6. All 17 #1012/#1013 panel overrides are commented out, leaving HUD defaults and saved preferences in effect. The sample omits `LARP_PSO_LOOKAHEAD` because current builds exclude #1049. Automatic fixes do not require fabricated enable switches. Diagnostics and unrelated prior experimental DILIH preallocation settings remain unchanged. Sample only, never deploy automatically.

## DLSS Neural Rendering setup

Use the existing `bin/dlss` folder; see [DLSS-Neural-Rendering.md](DLSS-Neural-Rendering.md) for official input download, pinned toolchain, openNR build and SHA-256 verification. Do not replace SR, RR or FG DLLs. The sample enables NR, but no DLL is distributed and the runtime trust check remains enabled.

For the enhanced branch’s F10 options, startup precedence and fallback behavior, see [Ray Reconstruction](Ray-Reconstruction.md).
