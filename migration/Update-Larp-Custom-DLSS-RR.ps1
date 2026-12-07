#Requires -Version 5.1
<#
.SYNOPSIS
Builds upstream LARP main with the custom PRs, the DLSS RR port, and five DropItLikeItsHot fixes.

.DESCRIPTION
The checkout is separate from the stock updater. Each run fetches current
upstream main and the listed PR heads, then merges the PRs in order. A merge
conflict stops the update before installation. After the PRs, the updater
applies RicerBoy-DropItLikeItsHot-commit-5e7292bb73a159731933d811bf557787719bd534.patch from beside this script and then cherry-picks the
three pinned DropItLikeItsHot commits and two targeted source ports.
The additional XMA audio patch is excluded. The ports preserve existing PR logic.
Use -PatchOnly to stop after verifying and committing the full source stack.
The updater leaves your launch.ps1 and its environment settings in place.

The updater deploys the executable and generated replacement shaders after a
successful symbol-stripped release build. Use -BuildOnly to compile without installing.

.EXAMPLE
.\Update-Larp-Custom-DLSS-RR.ps1

.EXAMPLE
.\Update-Larp-Custom-DLSS-RR.ps1 -RunTests -BuildOnly
#>
[CmdletBinding()]
param(
    [string]$GameRoot,
    [string]$SourceRoot,
    [switch]$RunTests,
    [switch]$BuildOnly,
    [switch]$PatchOnly,
    [switch]$SkipPrecompile,
    [ValidateRange(1,64)][int]$PrecompileJobs = 8
)

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false
$legacyRepository = 'https://github.com/gamingwithhomie/larp.git'
$repository = 'https://github.com/larpcity/larp.git'
$dilihRepository = 'https://github.com/RicerBoy/DropItLikeItsHot.git'
$dilihHdrCommit = '451cf6b7ef8cad7be1a026e88c8ed33b0b8ff20f'
$dilihCommits = @(
    '2ef9123256876f48dc2d0bf76b8aef533f15b67f'  # Cancel uploads for released pieces
    '69564964ecc5dc3d030cfc547d02fa0506456e5f'  # Split oversized indirect dispatches into four
    $dilihHdrCommit                          # HDR paper white, display detection and metadata
    'dae497b13d5ff054c4841e0941eb4e80e16d3aec'  # Filled texture levels and culling pipeline waits
    'f0fcc23866c091b89c2273b7b5a88497009fa0bf'  # Offline pipeline precompile
)
$target = 'x86_64-pc-windows-msvc'
$mainRef = 'refs/remotes/origin/main'
# The original stack was verified on upstream main 6ef5191; 0cef672 changes only CI.
$prNumbers = @(
    1074, 1419, 1161, 1558, 1049  # Pipeline waits, frame submission, Streamline
    666, 996                     # Decompression and thread priority; #1549 is in main
    1534, 1403, 1450              # RAM retention and VRAM residency
    1413, 1313, 1108              # Pipeline and shader cache
    763, 1552, 1308               # Audio, wait telemetry, bundled launchers
    1012, 1013                    # Medium, then large panel (#1011 is in main)
    432, 521                      # Tiled shadow translation, then replacement shader fixes
    # 1142, 1416, 1601, 1418      # Experimental HDR fixes, disabled after the visual regression
)

# Measured performance candidates, appended after the original stack.
$performancePrs = @(1964, 1965, 1966, 1926, 1874, 1983, 1959)

# Always fetch current upstream main and every selected PR head; no pinned PR fallback.

function Invoke-Checked {
    param([string]$Program, [string[]]$Arguments)

    & $Program @Arguments
    if ($LASTEXITCODE -ne 0) {
        throw "$Program $($Arguments -join ' ') failed with exit code $LASTEXITCODE."
    }
}

function Resolve-KnownPrMerge {
    param([int]$PrNumber)

    # Each resolution is tied to the exact three Git index stages reviewed for the conflict.
    # Anything else must be reviewed again before the updater can build it.
    $resolutions = @{
        1558 = @{
            Index = @'
100644 d1453af38c0034efdc53dff0643a66a6efdcfbc1 1	crates/larp-gpu/src/dlss.rs
100644 10a8132e2093f07848a3e4ad0fb5fb5678f00cdd 2	crates/larp-gpu/src/dlss.rs
100644 6dae1377da4061ac6e511765dfbeb8d7e4e948a1 3	crates/larp-gpu/src/dlss.rs
'@
            Reason = 'Preserve upstream GPU timing and the custom PR behavior.'
            Patch = @'
diff --git a/crates/larp-gpu/src/dlss.rs b/crates/larp-gpu/src/dlss.rs
--- a/crates/larp-gpu/src/dlss.rs
+++ b/crates/larp-gpu/src/dlss.rs
@@ -1517,6 +1517,102 @@
 /// (`crate::cardzones`).
 pub(crate) const CARD_UPSCALING: &str = "layer: DLSS upscaling";
 
+fn bias_mask_on_from(value: Option<&str>) -> bool {
+    value.is_some_and(|v| matches!(v.trim().to_ascii_lowercase().as_str(), "1" | "on" | "true"))
+}
+
+/// Opt-in bias-current-color mask (`LARP_DLSS_BIAS_MASK=1`): feeds the
+/// title's FidelityFX reactive mask (`0xD8`) to NGX as
+/// `DLSS.Input.Bias.Current.Color.Mask`. Off by default because the reactive
+/// mask (and the FidelityFX-only transparency/composition mask at `0x108`)
+/// can cause shimmer under Preset M/F.
+fn bias_mask_on() -> bool {
+    static ON: OnceLock<bool> = OnceLock::new();
+    *ON.get_or_init(|| bias_mask_on_from(std::env::var("LARP_DLSS_BIAS_MASK").ok().as_deref()))
+}
+
+/// Supported `FfxApiResourceState` bit-to-legacy-D3D12-state pairs
+/// (`ffxGetDX12StateFromResourceState`).
+const FFX_LEGACY_STATE_MAP: [(u32, u32); 9] = [
+    (1 << 0, 0),                              // FFX_API_RESOURCE_STATE_COMMON
+    (crate::ffx::STATE_UNORDERED_ACCESS, 0x8),
+    (crate::ffx::STATE_COMPUTE_READ, 0x40),
+    (1 << 3, 0x80),                           // pixel read
+    (1 << 4, 0x800),                          // copy source
+    (1 << 5, 0x400),                          // copy destination
+    (1 << 6, 0x200),                          // indirect argument
+    (1 << 8, 0x4),                            // render target
+    (1 << 9, 0x10),                           // depth attachment
+];
+
+const FFX_SUPPORTED_STATE_MASK: u32 = {
+    let mut mask = 0u32;
+    let mut i = 0;
+    while i < FFX_LEGACY_STATE_MAP.len() {
+        mask |= FFX_LEGACY_STATE_MAP[i].0;
+        i += 1;
+    }
+    mask
+};
+
+/// Result of translating `FfxApiResourceState` bits to legacy D3D12 states.
+#[derive(Debug, Clone, Copy, PartialEq, Eq)]
+struct FfxLegacyState {
+    legacy: u32,
+    unknown_bits: u32,
+}
+
+/// Translates `FfxApiResourceState` bits to legacy `D3D12_RESOURCE_STATES`
+/// while preserving any unsupported bits explicitly in `unknown_bits`.
+fn ffx_legacy_state(state: u32) -> FfxLegacyState {
+    let legacy = FFX_LEGACY_STATE_MAP
+        .iter()
+        .filter(|(bit, _)| state & bit != 0)
+        .fold(0, |s, (_, l)| s | l);
+    FfxLegacyState { legacy, unknown_bits: state & !FFX_SUPPORTED_STATE_MASK }
+}
+
+/// Plans the `(before, during)` legacy D3D12 resource states for the `0xD8`
+/// reactive mask (`initial -> 0x40 -> initial`). Skips transition when the flag
+/// is off, the resource has no host side, it is already compute-readable, or
+/// `state` carries unsupported FFX bits (so we never guess a source layout).
+fn plan_reactive_transition(enabled: bool, has_host_side: bool, state: u32) -> Option<u32> {
+    if !enabled || !has_host_side || state & crate::ffx::STATE_COMPUTE_READ != 0 {
+        return None;
+    }
+    let mapped = ffx_legacy_state(state);
+    if mapped.unknown_bits != 0 {
+        static SAID: AtomicBool = AtomicBool::new(false);
+        if !SAID.swap(true, Relaxed) {
+            tracing::warn!(
+                state = format_args!("{state:#x}"),
+                unknown_bits = format_args!("{:#x}", mapped.unknown_bits),
+                "DLSS: reactive mask resource has unsupported FFX state bits; skipping state transition (said once)"
+            );
+        }
+        return None;
+    }
+    Some(mapped.legacy)
+}
+
+/// Brackets an evaluation around `reactive` transitions (`from -> 0x40`,
+/// `evaluate`, `0x40 -> from`) when `from` is `Some`.
+fn with_reactive_transition<R>(
+    from: Option<u32>,
+    mut transition: impl FnMut(u32, u32),
+    evaluate: impl FnOnce() -> R,
+) -> R {
+    const NON_PIXEL_SHADER_RESOURCE: u32 = 0x40;
+    if let Some(initial) = from {
+        transition(initial, NON_PIXEL_SHADER_RESOURCE);
+    }
+    let result = evaluate();
+    if let Some(initial) = from {
+        transition(NON_PIXEL_SHADER_RESOURCE, initial);
+    }
+    result
+}
+
 /// `ffxDispatch(context, description)`: on an FSR context the runtime's
 /// dispatch ([`crate::fsr::dispatch`]), else DLSS evaluated where the
 /// title's list stands.
@@ -1538,9 +1634,14 @@
     let ctx = unsafe { &*ctx.cast::<Context>() };
     let title_list = read::<usize>(desc, 0x10) as This;
     // `FfxApiResource`: the resource first, 0x30 bytes each.
+    // `0xD8` (reactive mask) and `0x108` (transparency & composition mask)
+    // are intentionally skipped by default to avoid Preset M/F shimmer;
+    // `LARP_DLSS_BIAS_MASK=1` passes `0xD8` as `DLSS.Input.Bias.Current.Color.Mask`.
     let resource = |offset: usize| read::<usize>(desc, offset) as This;
     let (color, depth, vectors, exposure, out) =
         (resource(0x18), resource(0x48), resource(0x78), resource(0xA8), resource(0x138));
+    let reactive = resource(0xD8);
+    let reactive_state: u32 = read(desc, 0x100);
     let mut jitter: [f32; 2] = [read(desc, 0x168), read(desc, 0x16C)];
     if ctx.fsr.is_none() && NGX.get().is_some_and(|ngx| ngx.negate_jitter) {
         jitter = [-jitter[0], -jitter[1]];
@@ -1671,42 +1772,56 @@
             return;
         };
         crate::cardzones::own(list, "layer: upscaler (DLSS)");
+        let reactive_on = bias_mask_on();
+        let bias_move = plan_reactive_transition(
+            reactive_on,
+            !reactive.is_null() && crate::resource::host_side(reactive).is_some(),
+            reactive_state,
+        );
         let map = Map { params: feature.params as *mut Params, layout: ngx.layout };
         crate::cardzones::own(list, CARD_UPSCALING);
-        let (result, reset) = {
-            let _held = lock();
-            if feature.history.skipped(dispatch) && !reset {
-                // Said for the first few: a release build counts resets nowhere else.
-                static SAID: AtomicU64 = AtomicU64::new(0);
-                if SAID.fetch_add(1, Relaxed) < 3 {
-                    tracing::info!(
-                        dispatch,
-                        "DLSS: history restarted, the upscaler did not get the dispatch before this one (said 3 times at most)"
-                    );
+        let (result, reset) = with_reactive_transition(
+            bias_move,
+            |before, after| crate::barriers::title_transition(list, reactive as usize, u32::MAX, before, after),
+            || {
+                let bias_mask = if reactive_on { input(list, reactive) } else { None };
+                let _held = lock();
+                if feature.history.skipped(dispatch) && !reset {
+                    // Said for the first few: a release build counts resets nowhere else.
+                    static SAID: AtomicU64 = AtomicU64::new(0);
+                    if SAID.fetch_add(1, Relaxed) < 3 {
+                        tracing::info!(
+                            dispatch,
+                            "DLSS: history restarted, the upscaler did not get the dispatch before this one (said 3 times at most)"
+                        );
+                    }
                 }
-            }
-            let reset = feature.history.needs_reset(dispatch, reset);
-            map.set_resource(c"Color", color);
-            map.set_resource(c"Output", out);
-            map.set_resource(c"Depth", depth);
-            map.set_resource(c"MotionVectors", vectors);
-            map.set_resource(c"ExposureTexture", exposure.unwrap_or(std::ptr::null_mut()));
-            map.set_f32(c"Jitter.Offset.X", jitter[0]);
-            map.set_f32(c"Jitter.Offset.Y", jitter[1]);
-            map.set_f32(c"MV.Scale.X", if scale[0] == 0.0 { 1.0 } else { scale[0] });
-            map.set_f32(c"MV.Scale.Y", if scale[1] == 0.0 { 1.0 } else { scale[1] });
-            map.set_i32(c"Reset", i32::from(reset));
-            map.set_f32(c"Sharpness", 0.0);
-            map.set_u32(c"DLSS.Render.Subrect.Dimensions.Width", render[0]);
-            map.set_u32(c"DLSS.Render.Subrect.Dimensions.Height", render[1]);
-            map.set_f32(c"DLSS.Pre.Exposure", if pre_exposure == 0.0 { 1.0 } else { pre_exposure });
-            map.set_f32(c"DLSS.Exposure.Scale", 1.0);
-            map.set_f32(c"FrameTimeDeltaInMsec", frame_ms);
-            // SAFETY: an open host list, a live feature and its map.
-            let result = unsafe { (ngx.evaluate)(raw, feature.handle as *const c_void, map.params, std::ptr::null()) };
-            feature.history.evaluated(dispatch, result);
-            (result, reset)
-        };
+                let reset = feature.history.needs_reset(dispatch, reset);
+                if reactive_on {
+                    map.set_resource(c"DLSS.Input.Bias.Current.Color.Mask", bias_mask.unwrap_or(std::ptr::null_mut()));
+                }
+                map.set_resource(c"Color", color);
+                map.set_resource(c"Output", out);
+                map.set_resource(c"Depth", depth);
+                map.set_resource(c"MotionVectors", vectors);
+                map.set_resource(c"ExposureTexture", exposure.unwrap_or(std::ptr::null_mut()));
+                map.set_f32(c"Jitter.Offset.X", jitter[0]);
+                map.set_f32(c"Jitter.Offset.Y", jitter[1]);
+                map.set_f32(c"MV.Scale.X", if scale[0] == 0.0 { 1.0 } else { scale[0] });
+                map.set_f32(c"MV.Scale.Y", if scale[1] == 0.0 { 1.0 } else { scale[1] });
+                map.set_i32(c"Reset", i32::from(reset));
+                map.set_f32(c"Sharpness", 0.0);
+                map.set_u32(c"DLSS.Render.Subrect.Dimensions.Width", render[0]);
+                map.set_u32(c"DLSS.Render.Subrect.Dimensions.Height", render[1]);
+                map.set_f32(c"DLSS.Pre.Exposure", if pre_exposure == 0.0 { 1.0 } else { pre_exposure });
+                map.set_f32(c"DLSS.Exposure.Scale", 1.0);
+                map.set_f32(c"FrameTimeDeltaInMsec", frame_ms);
+                // SAFETY: an open host list, a live feature and its map.
+                let result = unsafe { (ngx.evaluate)(raw, feature.handle as *const c_void, map.params, std::ptr::null()) };
+                feature.history.evaluated(dispatch, result);
+                (result, reset)
+            },
+        );
         // NGX left the list in a state of its own.
         state.after_foreign(list);
         // The list's run needs the feature: released only after it.
@@ -1757,7 +1872,10 @@
 
 #[cfg(test)]
 mod tests {
-    use super::{History, parse_negate_jitter};
+    use super::{
+        FFX_LEGACY_STATE_MAP, FfxLegacyState, History, bias_mask_on_from, ffx_legacy_state,
+        parse_negate_jitter, plan_reactive_transition, with_reactive_transition,
+    };
 
     const NGX_SUCCESS: u32 = 1;
     const NGX_FAIL: u32 = 0xBAD0_0000;
@@ -1798,6 +1916,122 @@
         assert!(history.skipped(3));
         history.evaluated(3, NGX_FAIL);
         assert!(!history.skipped(4));
+    }
+
+    #[test]
+    fn ffx_legacy_state_covers_all_supported_combinations_and_flags_unknown_bits() {
+        // Test every subset of the 9 supported FFX state bits (2^9 = 512 combinations).
+        for subset in 0..(1u32 << FFX_LEGACY_STATE_MAP.len()) {
+            let mut ffx_state = 0u32;
+            let mut expected_legacy = 0u32;
+            for (idx, &(ffx_bit, legacy_bit)) in FFX_LEGACY_STATE_MAP.iter().enumerate() {
+                if subset & (1 << idx) != 0 {
+                    ffx_state |= ffx_bit;
+                    expected_legacy |= legacy_bit;
+                }
+            }
+            assert_eq!(
+                ffx_legacy_state(ffx_state),
+                FfxLegacyState { legacy: expected_legacy, unknown_bits: 0 },
+                "subset {subset:#x} (ffx_state={ffx_state:#x})"
+            );
+        }
+
+        // Unsupported bits (bit 7 and bits 10..=31) are surfaced explicitly rather
+        // than dropped or collapsed to COMMON (`0x0`), and `plan_reactive_transition`
+        // refuses to emit transitions for them.
+        for bit in std::iter::once(7).chain(10..32) {
+            let unknown = 1u32 << bit;
+            assert_eq!(
+                ffx_legacy_state(unknown),
+                FfxLegacyState { legacy: 0, unknown_bits: unknown },
+                "bit {bit}"
+            );
+            assert_eq!(
+                ffx_legacy_state(crate::ffx::STATE_UNORDERED_ACCESS | unknown),
+                FfxLegacyState { legacy: 0x8, unknown_bits: unknown },
+                "bit {bit} with UAV"
+            );
+            assert_eq!(plan_reactive_transition(true, true, unknown), None, "bit {bit}");
+            assert_eq!(
+                plan_reactive_transition(true, true, crate::ffx::STATE_UNORDERED_ACCESS | unknown),
+                None,
+                "bit {bit} with UAV"
+            );
+        }
+        assert_eq!(
+            ffx_legacy_state(crate::ffx::STATE_UNORDERED_ACCESS | (1 << 7) | (1 << 12)),
+            FfxLegacyState { legacy: 0x8, unknown_bits: (1 << 7) | (1 << 12) }
+        );
+    }
+
+    #[test]
+    fn reactive_mask_0xd8_transitions_initial_to_compute_read_and_restores_original() {
+        // Non-compute-readable states transition initial -> 0x40 (NON_PIXEL_SHADER_RESOURCE) -> initial.
+        for (ffx_state, expected_legacy) in [
+            (0, 0x0),
+            (1 << 0, 0x0),
+            (crate::ffx::STATE_UNORDERED_ACCESS, 0x8),
+            (1 << 3, 0x80),
+            (1 << 4, 0x800),
+            (1 << 5, 0x400),
+            (1 << 6, 0x200),
+            (1 << 8, 0x4),
+            (1 << 9, 0x10),
+        ] {
+            let from = plan_reactive_transition(true, true, ffx_state);
+            assert_eq!(from, Some(expected_legacy), "ffx_state={ffx_state:#x}");
+
+            let log = std::cell::RefCell::new(Vec::new());
+            let out = with_reactive_transition(
+                from,
+                |before, after| log.borrow_mut().push(("barrier", before, after)),
+                || {
+                    log.borrow_mut().push(("evaluate", 0, 0));
+                    42u32
+                },
+            );
+            assert_eq!(out, 42);
+            assert_eq!(
+                *log.borrow(),
+                vec![
+                    ("barrier", expected_legacy, 0x40),
+                    ("evaluate", 0, 0),
+                    ("barrier", 0x40, expected_legacy),
+                ]
+            );
+        }
+
+        // Already compute-readable (alone or combined with pixel-read) emits zero transitions.
+        for compute_readable in [
+            crate::ffx::STATE_COMPUTE_READ,
+            crate::ffx::STATE_PIXEL_COMPUTE_READ,
+            crate::ffx::STATE_COMPUTE_READ | crate::ffx::STATE_UNORDERED_ACCESS,
+        ] {
+            assert_eq!(plan_reactive_transition(true, true, compute_readable), None);
+            let mut barriers = Vec::new();
+            with_reactive_transition(
+                plan_reactive_transition(true, true, compute_readable),
+                |b, a| barriers.push((b, a)),
+                || {},
+            );
+            assert!(barriers.is_empty());
+        }
+
+        // Disabled flag, missing host side, or unknown bits emit no transitions.
+        for off in [None, Some(""), Some("0"), Some("off"), Some("false")] {
+            assert!(!bias_mask_on_from(off), "expected false for {off:?}");
+        }
+        for on in [Some("1"), Some(" 1 "), Some("on"), Some("TRUE")] {
+            assert!(bias_mask_on_from(on), "expected true for {on:?}");
+        }
+        assert_eq!(plan_reactive_transition(false, true, crate::ffx::STATE_UNORDERED_ACCESS), None);
+        assert_eq!(plan_reactive_transition(true, false, crate::ffx::STATE_UNORDERED_ACCESS), None);
+        assert_eq!(plan_reactive_transition(true, true, 1 << 7), None);
+        assert_eq!(
+            plan_reactive_transition(true, true, crate::ffx::STATE_UNORDERED_ACCESS | (1 << 10)),
+            None
+        );
     }
 }
 
'@
        }
        1534 = @{
            Index = @'
100644 5cf3ff738b8ba79fef948e9273045c1faff9efc2 1	crates/larp-gpu/src/cardzones.rs
100644 9221835fc974a6cc8ac1ebfd6af30fdcb128f59c 2	crates/larp-gpu/src/cardzones.rs
100644 f96bef0a9b0039316acfd3a4d1bf1b40ea4c8769 3	crates/larp-gpu/src/cardzones.rs
'@
            Reason = 'Preserve upstream GPU timing and the custom PR behavior.'
            Patch = @'
diff --git a/crates/larp-gpu/src/cardzones.rs b/crates/larp-gpu/src/cardzones.rs
--- a/crates/larp-gpu/src/cardzones.rs
+++ b/crates/larp-gpu/src/cardzones.rs
@@ -216,15 +216,19 @@
         self.marks.lock().unwrap_or_else(|e| e.into_inner())
     }
 
+    fn clear_marks(&self) {
+        self.key.store(0, Ordering::Relaxed);
+        let mut m = self.marks();
+        m.marks.clear();
+        (m.on, m.closed, m.probed) = (false, 0, false);
+    }
+
     /// For a list taken into use again.
     pub(crate) fn reset(&self) {
         if !on() {
             return;
         }
-        self.key.store(0, Ordering::Relaxed);
-        let mut m = self.marks();
-        m.marks.clear();
-        (m.on, m.closed, m.probed) = (false, 0, false);
+        self.clear_marks();
     }
 }
 
@@ -393,7 +397,78 @@
 
 /// Layers whose runs were read, or will not be: their timestamps are
 /// used again by the next [`layer`].
-static SPARE: Mutex<Vec<Layer>> = Mutex::new(Vec::new());
+static SPARE: Mutex<SpareLayers> = Mutex::new(SpareLayers::new());
+/// Maximum number of spare [`Layer`] objects retained for reuse.
+const MAX_SPARE_LAYERS: usize = 32;
+/// Maximum retained byte footprint across spare [`Layer`] entries in [`SPARE`].
+const MAX_SPARE_BYTES: usize = 16 * 1024 * 1024;
+
+#[derive(Default)]
+struct SpareLayers {
+    layers: Vec<Layer>,
+    bytes: usize,
+}
+
+fn layer_retained_bytes(layer: &Layer) -> usize {
+    let m = layer.zones.marks();
+    let marks_bytes = m.marks.capacity() * std::mem::size_of::<Mark>()
+        + m.marks
+            .iter()
+            .map(|mark| match &mark.name {
+                Cow::Owned(name) => name.capacity(),
+                Cow::Borrowed(_) => 0,
+            })
+            .sum::<usize>();
+    let stamps_bytes = m.stamps.as_ref().map_or(0, |s| {
+        (usize::try_from(s.count).unwrap_or(0) * std::mem::size_of::<u64>() * 2)
+            .next_multiple_of(64 << 10)
+    });
+    std::mem::size_of::<Layer>() + marks_bytes + stamps_bytes
+}
+
+impl SpareLayers {
+    const fn new() -> Self {
+        Self { layers: Vec::new(), bytes: 0 }
+    }
+
+    fn pop(&mut self) -> Option<Layer> {
+        let layer = self.layers.pop()?;
+        self.bytes = self.bytes.saturating_sub(layer_retained_bytes(&layer));
+        Some(layer)
+    }
+
+    fn extend(&mut self, incoming: Vec<Layer>) -> Vec<Layer> {
+        let mut excess = Vec::new();
+        for layer in incoming {
+            if self.layers.len() >= MAX_SPARE_LAYERS {
+                excess.push(layer);
+                continue;
+            }
+            let bytes = layer_retained_bytes(&layer);
+            if self.bytes.saturating_add(bytes) <= MAX_SPARE_BYTES {
+                self.bytes += bytes;
+                self.layers.push(layer);
+            } else {
+                excess.push(layer);
+            }
+        }
+        excess
+    }
+}
+
+fn return_spare(layers: Vec<Layer>) {
+    if layers.is_empty() {
+        return;
+    }
+    for layer in &layers {
+        layer.zones.clear_marks();
+    }
+    let excess = {
+        let mut spare = SPARE.lock().unwrap_or_else(|e| e.into_inner());
+        spare.extend(layers)
+    };
+    drop(excess);
+}
 
 /// At the start of `list`, a list of the layer's own, open and recorded
 /// while a submission is prepared on this thread (or, the present's copy,
@@ -566,7 +641,7 @@
     }
     SENT.take();
     let layers = LAYERS.with(|l| std::mem::take(&mut *l.borrow_mut()));
-    SPARE.lock().unwrap_or_else(|e| e.into_inner()).extend(layers);
+    return_spare(layers);
 }
 
 /// As a flight lands, before its title list of place `run` in the order
@@ -582,7 +657,7 @@
     for layer in &done {
         landed_on(layer.queue, &layer.zones, if layer.ahead { layer.sent } else { sent });
     }
-    SPARE.lock().unwrap_or_else(|e| e.into_inner()).extend(done);
+    return_spare(done);
 }
 
 /// A host queue's row in the profiler, and when the profiler was last told
@@ -1017,3 +1092,60 @@
         assert_eq!(names, wanted);
     }
 }
+
+#[cfg(test)]
+mod tests {
+    use super::*;
+
+    fn test_layer_with_marks_capacity(cap: usize) -> Layer {
+        let zones = OnList::default();
+        zones.marks().marks.reserve_exact(cap);
+        Layer { list: 0, zones, queue: 0, ahead: false, at: None, sent: Sending::default() }
+    }
+
+    #[test]
+    fn return_spare_caps_retained_layers_at_max() {
+        let mut spare = SpareLayers::new();
+        let incoming = (0..MAX_SPARE_LAYERS + 12).map(|_| test_layer_with_marks_capacity(0)).collect();
+        let excess = spare.extend(incoming);
+        assert_eq!(spare.layers.len(), MAX_SPARE_LAYERS);
+        assert_eq!(excess.len(), 12);
+        let more_excess = spare.extend(vec![
+            test_layer_with_marks_capacity(0),
+            test_layer_with_marks_capacity(0),
+        ]);
+        assert_eq!(spare.layers.len(), MAX_SPARE_LAYERS);
+        assert_eq!(more_excess.len(), 2);
+        while spare.pop().is_some() {}
+        assert_eq!(spare.bytes, 0);
+    }
+
+    #[test]
+    fn return_spare_bounds_retained_bytes_under_high_water_frame() {
+        let mut spare = SpareLayers::new();
+        let mark_size = std::mem::size_of::<Mark>();
+        let marks_per_layer = (1024 * 1024) / mark_size;
+        let high_water: Vec<Layer> =
+            (0..24).map(|_| test_layer_with_marks_capacity(marks_per_layer)).collect();
+
+        let excess = spare.extend(high_water);
+        assert!(!excess.is_empty());
+        assert!(spare.layers.len() < MAX_SPARE_LAYERS);
+        assert!(spare.bytes <= MAX_SPARE_BYTES);
+
+        let actual_marks_bytes: usize =
+            spare.layers.iter().map(|l| l.zones.marks().marks.capacity() * mark_size).sum();
+        assert!(actual_marks_bytes <= MAX_SPARE_BYTES);
+        assert_eq!(spare.bytes, spare.layers.iter().map(layer_retained_bytes).sum::<usize>());
+
+        let oversized = test_layer_with_marks_capacity((MAX_SPARE_BYTES / mark_size) + 1024);
+        let small = test_layer_with_marks_capacity(4);
+        let mixed_excess = spare.extend(vec![oversized, small]);
+        assert_eq!(mixed_excess.len(), 1);
+        assert!(spare.bytes <= MAX_SPARE_BYTES);
+
+        while spare.pop().is_some() {}
+        assert!(spare.layers.is_empty());
+        assert_eq!(spare.bytes, 0);
+    }
+}
'@
        }
        1074 = @{
            Index = @'
100644 e3c41539638be6fff1b3b93eea8964aed24456a9 1	crates/larp-gpu/src/pipeline/make.rs
100644 743e9004db4f8ce55d27ec002694add2abd7494f 2	crates/larp-gpu/src/pipeline/make.rs
100644 6c4bd21e9054c290d427f6d0d42baf04b190f9aa 3	crates/larp-gpu/src/pipeline/make.rs
100644 c816aa3781f5fa4ed2a712e0690d6c08744e5f06 1	docs/environment-variables.md
100644 268cd15184e34ffd9b5728f309174b08b46060ea 2	docs/environment-variables.md
100644 5d4ed5a2d5134e656daa08dd86bd39f1b4bb8293 3	docs/environment-variables.md
100644 9c6e66f09b68896668b900d8eb8c42f75d15f15b 1	docs/faq.md
100644 1441392dc6e451807dbb42eb1dead192615a937a 2	docs/faq.md
100644 4e5a19baf34356369b05e15fb8d4abfed553e338 3	docs/faq.md
'@
            Reason = 'Keep upstream quad-mask behavior and the opt-in multi-drop policy and tests.'
            Patch = @'
diff --git a/crates/larp-gpu/src/pipeline/make.rs b/crates/larp-gpu/src/pipeline/make.rs
index 43be39c..4bf6d3b 100644
--- a/crates/larp-gpu/src/pipeline/make.rs
+++ b/crates/larp-gpu/src/pipeline/make.rs
@@ -509,6 +509,7 @@ pub(crate) fn ready(p: &Arc<Pending>) -> Option<&HostPipeline> {
             p.lasting(),
             p.base.is_some(),
             p.dropped_once.load(Ordering::Relaxed),
+            pipeline_wait_multi_drop(),
             pipeline_wait_budget(),
             quad_variant_waits(),
         ) {
@@ -520,7 +521,7 @@ pub(crate) fn ready(p: &Arc<Pending>) -> Option<&HostPipeline> {
             }
             BudgetedWait::Wait(budget) => {
                 wait_budgeted(p, frame, budget);
-                if p.made.get().is_none() {
+                if p.made.get().is_none() && !pipeline_wait_multi_drop() {
                     // This pipeline has now lost a draw to the budget once;
                     // the next ask waits in full (below), so an unknown
                     // one-time draw can only be lost once, never forever.
@@ -559,6 +560,7 @@ fn budgeted_wait(
     lasting: bool,
     is_quad_variant: bool,
     dropped_once: bool,
+    multi_drop: bool,
     budget: Option<Duration>,
     quad_variant_waits: bool,
 ) -> BudgetedWait {
@@ -570,7 +572,7 @@ fn budgeted_wait(
     }
     match budget {
         Some(_) if !lasting && is_quad_variant => BudgetedWait::SkipQuadVariant,
-        Some(d) if !lasting && !dropped_once => BudgetedWait::Wait(d),
+        Some(d) if !lasting && (multi_drop || !dropped_once) => BudgetedWait::Wait(d),
         _ => BudgetedWait::DefaultPath,
     }
 }
@@ -598,6 +600,36 @@ fn parse_wait_budget(raw: Option<&str>) -> Option<Duration> {
     (ms > 0).then(|| Duration::from_millis(ms))
 }
 
+/// `LARP_PIPELINE_WAIT_MULTI_DROP` parse: explicit `1`/`true`/`on` → on,
+/// explicit `0`/`false`/`off` → off, unset/empty → `default_on`.
+fn parse_multi_drop(raw: Option<&str>, default_on: bool) -> bool {
+    match raw.map(|v| v.trim().to_ascii_lowercase()).filter(|s| !s.is_empty()) {
+        None => default_on,
+        Some(v) => matches!(v.as_str(), "1" | "true" | "on"),
+    }
+}
+
+/// When `LARP_PIPELINE_WAIT_MS` is set **and** `LARP_PIPELINE_WAIT_MULTI_DROP=1`,
+/// keep using the per-frame wait budget for non-lasting pipelines across frames
+/// instead of falling back to a full blocking wait after the first drop
+/// (`dropped_once`). Explicit opt-in only (default off): a draw can then be
+/// skipped every frame until its pipeline is ready — #942 saw persistent
+/// lighting/water defects under repeated drops. `Pending::lasting` still waits
+/// in full.
+fn pipeline_wait_multi_drop() -> bool {
+    static ON: OnceLock<bool> = OnceLock::new();
+    *ON.get_or_init(|| {
+        let on = parse_multi_drop(std::env::var("LARP_PIPELINE_WAIT_MULTI_DROP").ok().as_deref(), false);
+        if on {
+            tracing::info!(
+                "pipelines: non-lasting graphics pipelines keep per-frame wait budget across frames \
+                 (LARP_PIPELINE_WAIT_MULTI_DROP=1); a draw may be skipped every frame until ready"
+            );
+        }
+        on
+    })
+}
+
 /// Opt-in per-frame wait budget (`LARP_PIPELINE_WAIT_MS=<ms>`) for
 /// non-lasting graphics pipelines. Unset or 0 keeps the default wait path.
 fn pipeline_wait_budget() -> Option<Duration> {
@@ -1935,6 +1967,19 @@ mod tests {
         assert_eq!(parse_wait_budget(Some(" 12 ")), Some(Duration::from_millis(12)));
     }
 
+    #[test]
+    fn parse_multi_drop_handles_opt_in_and_default() {
+        assert!(!parse_multi_drop(None, false));
+        assert!(parse_multi_drop(None, true));
+        assert!(parse_multi_drop(Some(""), true));
+        assert!(!parse_multi_drop(Some("0"), true));
+        assert!(!parse_multi_drop(Some("false"), true));
+        assert!(!parse_multi_drop(Some("off"), true));
+        assert!(parse_multi_drop(Some("1"), false));
+        assert!(parse_multi_drop(Some(" true "), false));
+        assert!(parse_multi_drop(Some("ON"), false));
+    }
+
     #[test]
     fn default_workers_are_capped_by_memory_and_never_exceed_the_processors_share() {
         // 12 threads: 9 by the processors, 8 with 32 GiB (reported as 31).
@@ -2073,22 +2118,26 @@ mod tests {
         for lasting in [false, true] {
             for is_quad in [false, true] {
                 for dropped_once in [false, true] {
-                    assert_eq!(budgeted_wait(lasting, is_quad, dropped_once, None, true), BudgetedWait::DefaultPath);
+                    assert_eq!(budgeted_wait(lasting, is_quad, dropped_once, false, None, true), BudgetedWait::DefaultPath);
                 }
             }
         }
         // Lasting pipelines keep the default wait path.
-        assert_eq!(budgeted_wait(true, false, false, b, true), BudgetedWait::DefaultPath);
-        assert_eq!(budgeted_wait(true, true, false, b, true), BudgetedWait::DefaultPath);
+        assert_eq!(budgeted_wait(true, false, false, false, b, true), BudgetedWait::DefaultPath);
+        assert_eq!(budgeted_wait(true, true, false, false, b, true), BudgetedWait::DefaultPath);
         // Non-lasting quad_mask variants skip spending wait budget (base fallback).
-        assert_eq!(budgeted_wait(false, true, false, b, true), BudgetedWait::SkipQuadVariant);
-        assert_eq!(budgeted_wait(false, true, true, b, true), BudgetedWait::SkipQuadVariant);
+        assert_eq!(budgeted_wait(false, true, false, false, b, true), BudgetedWait::SkipQuadVariant);
+        assert_eq!(budgeted_wait(false, true, true, false, b, true), BudgetedWait::SkipQuadVariant);
         // Normal non-lasting pipelines spend budget once, then fall back to DefaultPath.
         assert_eq!(
-            budgeted_wait(false, false, false, b, true),
+            budgeted_wait(false, false, false, false, b, true),
+            BudgetedWait::Wait(Duration::from_millis(8))
+        );
+        assert_eq!(budgeted_wait(false, false, true, false, b, true), BudgetedWait::DefaultPath);
+        assert_eq!(
+            budgeted_wait(false, false, true, true, b, true),
             BudgetedWait::Wait(Duration::from_millis(8))
         );
-        assert_eq!(budgeted_wait(false, false, true, b, true), BudgetedWait::DefaultPath);
     }
 
     #[test]
@@ -2105,16 +2154,16 @@ mod tests {
         let b = Some(Duration::from_millis(8));
         for budget in [None, b] {
             for dropped_once in [false, true] {
-                assert_eq!(budgeted_wait(false, true, dropped_once, budget, false), BudgetedWait::SkipQuadVariant);
+                assert_eq!(budgeted_wait(false, true, dropped_once, false, budget, false), BudgetedWait::SkipQuadVariant);
                 // A lasting variant (a bake target) keeps the default wait.
-                assert_eq!(budgeted_wait(true, true, dropped_once, budget, false), BudgetedWait::DefaultPath);
+                assert_eq!(budgeted_wait(true, true, dropped_once, false, budget, false), BudgetedWait::DefaultPath);
             }
         }
         // Other pipelines are unchanged by it.
-        assert_eq!(budgeted_wait(false, false, false, None, false), BudgetedWait::DefaultPath);
-        assert_eq!(budgeted_wait(true, false, false, None, false), BudgetedWait::DefaultPath);
+        assert_eq!(budgeted_wait(false, false, false, false, None, false), BudgetedWait::DefaultPath);
+        assert_eq!(budgeted_wait(true, false, false, false, None, false), BudgetedWait::DefaultPath);
         assert_eq!(
-            budgeted_wait(false, false, false, b, false),
+            budgeted_wait(false, false, false, false, b, false),
             BudgetedWait::Wait(Duration::from_millis(8))
         );
     }
diff --git a/docs/environment-variables.md b/docs/environment-variables.md
index 594ed04..fd1b7af 100644
--- a/docs/environment-variables.md
+++ b/docs/environment-variables.md
@@ -108,6 +108,7 @@ Set these in `Larp\bin\launch.ps1` (or in your shell before running `larp.exe ru
 | `LARP_PIPELINE_CACHE_DIR` | `<folder>` | unset (`pipelines\` under `LARP_CACHE_DIR`) | Folder for the compiled pipeline cache only (`blobs-windows-v1-*`, `created-pipelines.bin`, `created-shaders.bin`, `quad-pipelines.txt`), e.g. on another drive; everything else stays under `LARP_CACHE_DIR`. Created if missing. Also `pipeline_cache_dir = <folder>` in `data\<title id>\settings.ini`; the variable wins over the file. A folder that cannot be created (or is inside the larp source tree) is reported with one warning and the default is used. Moving the folder does not move existing files: copy them, or the pipelines are compiled again. |
 | `LARP_PIPELINE_BLOBS` | `0`, `1` | `1` | `0` keeps no compiled pipelines on disk (`pipelines\blobs-*`) and loads none from there: every pipeline is compiled anew each run, while the lists of earlier runs' pipelines are kept. A workaround for corruption from cached blobs under Wine with Mesa RADV (#732). |
 | `LARP_PIPELINE_WAIT_MS` | `<ms>` (e.g. `8`) | `0` (off) | Opt-in per-frame wait budget (ms) for non-lasting graphics pipelines to eliminate shader-compilation hitches while driving. |
+| `LARP_PIPELINE_WAIT_MULTI_DROP` | `0`, `1` | `0` | With `LARP_PIPELINE_WAIT_MS` set, keeps the per-frame wait budget after the first drop for non-lasting graphics pipelines (explicit opt-in). A draw may then be skipped every frame until its pipeline is ready — can leave persistent visual defects on some passes (#942); default off preserves one-drop-then-block. `Pending::lasting` still waits in full. |
 | `LARP_QUAD_VARIANT_WAIT` | `1` | off | A draw waits for its quad mask variant being made, as before. Off: drawn with its base pipeline until the workers have made it (a few frames, the first time), instead of the title's thread making it (up to seconds). |
 | `LARP_KEEP_DRAWN_PIPELINES` | `0`, `off`, `false`, `no` to disable | `1` (on) | Keeps only the graphics pipelines that actual draws asked for in earlier runs (`drawn-pipelines.txt`) resident in RAM at startup to eliminate first-use hitches without requiring 64 GB RAM. Automatically pauses retention if Windows commit headroom falls below 4 GiB, and is disabled during `LARP_PRELOAD=1` runs. |
 | `LARP_KEEP_GRAPHICS_PIPELINES` | `0`, `1` | `0` (off) | Keeps warmed graphics pipelines in system RAM to reduce first-use hitches. Enable only with **64 GB or more of installed system RAM** and sufficient Windows commit headroom. The page file and memory committed by other processes affect that headroom. The log reports current commit and the limit at startup, warns below 64 GiB of startup headroom, and checks every 30 seconds for headroom below 8 GiB during play. Set `keep_graphics_pipelines = on` under `[layer]` in `data\<title id>\settings.ini` for a persistent setting. The environment variable takes precedence when set. Restart to apply. |
diff --git a/docs/faq.md b/docs/faq.md
index db6bf35..3571fb3 100644
--- a/docs/faq.md
+++ b/docs/faq.md
@@ -56,7 +56,7 @@ Two possibilities:
   4. On 16 GB RAM PCs, make sure your Windows **Pagefile (Virtual Memory)** is enabled on an SSD (System Managed or 16–32 GB).
 - **Stutters / frame drops in new areas:**
   - Update to **v1.1.11+** (or **v1.1.11-amd** on AMD), which includes `drawn-pipelines.txt` hot-PSO residency (eliminates first-use driving hitches from launch #2 onward on 16–32 GB PCs), the `v1.1.9` CPU/frame-time speedups (+12% FPS, -41% spikes), the `v1.1.8` RAM leak (`#795`/`#826`) and 5-second GPU settle hitch (`#464`) fixes, and decoupled XMA audio (`#515` + `LARP_AUDIO_LOCK=1`).
-  - Optional tuning flags that **actually exist in `larp`**: `LARP_PIPELINE_WAIT_MS=8` (8 ms per-frame graphics pipeline wait budget), `LARP_KEPT_MIPS_MB=512` (8–12 GB VRAM relief), `LARP_KEEP_GRAPHICS_PIPELINES=1` (keep *all* ~100k warmed graphics PSOs — **64 GB+ RAM only**), and `LARP_WAIT_SPIN_US=50` (opt-in polling for all title-imported non-alertable single-object waits; no caller-RVA filter yet; set it in the process environment before launch; off by default, capped at 200 µs; start at 50 µs and benchmark the same route because longer spins can hurt frame time). Finite wait timeouts can be extended by the configured spin window plus one in-flight polling call. *(The older `LARP_WAIT_SPIN` name without `_US`, plus flags copied from other chats/forks such as `LARP_SUBMIT_SPLIT`, `LARP_PASSES_HOT`, `LARP_QUIET_WAITS`, `LARP_TEXTURE_ROOM_PERCENT`, or `LARP_KEEP_PIPELINES`, remain no-ops in `larp`.)*
+  - Optional tuning flags that **actually exist in `larp`**: `LARP_PIPELINE_WAIT_MS=8` (8 ms per-frame graphics pipeline wait budget; after the first budget miss, later frames wait in full unless you also set `LARP_PIPELINE_WAIT_MULTI_DROP=1` — opt-in; a draw may then be skipped every frame until its pipeline is ready, which can leave persistent visual defects on some passes), `LARP_KEPT_MIPS_MB=512` (8–12 GB VRAM relief), `LARP_KEEP_GRAPHICS_PIPELINES=1` (keep *all* ~100k warmed graphics PSOs — **64 GB+ RAM only**), and `LARP_WAIT_SPIN_US=50` (opt-in polling for all title-imported non-alertable single-object waits; no caller-RVA filter yet; set it in the process environment before launch; off by default, capped at 200 µs; start at 50 µs and benchmark the same route because longer spins can hurt frame time). Finite wait timeouts can be extended by the configured spin window plus one in-flight polling call. *(The older `LARP_WAIT_SPIN` name without `_US`, plus flags copied from other chats/forks such as `LARP_SUBMIT_SPLIT`, `LARP_PASSES_HOT`, `LARP_QUIET_WAITS`, `LARP_TEXTURE_ROOM_PERCENT`, or `LARP_KEEP_PIPELINES`, remain no-ops in `larp`.)*
   - Ensure the game and `Larp\cache` are on an **NVMe SSD** (you can move `cache\pipelines` to another SSD with `LARP_PIPELINE_CACHE_DIR` or `pipeline_cache_dir` in `settings.ini`), and optionally run `2b-Optional-Defender-Exclusion-RunAsAdmin.bat` to stop Windows Defender from scanning 75,000 `.blob` writes.
   - Since **v1.1.7 (#376)**, native Windows caches are automatically scoped by GPU and driver version (`blobs-windows-v1-...`), so you no longer need to manually wipe `cache\` after updating GPU drivers (though you can delete old legacy `cache\pipelines\blobs\` folders afterwards to reclaim ~6 GB).
 
'@
        }
        1049 = @{
            Index = @'
100644 b9730aeab0b247ca7932ccc8d78d18dcae73bdfe 1	crates/larp-gpu/src/pipeline/make.rs
100644 4bf6d3bcc628af8ba9c891b218ed5e385b35480a 2	crates/larp-gpu/src/pipeline/make.rs
100644 0821cec7fa507cdd27f1a378733f7c225aac17f9 3	crates/larp-gpu/src/pipeline/make.rs
'@
            Reason = 'Keep quad-mask residency and speculative PSO lookahead.'
            Patch = @'
diff --git a/crates/larp-gpu/src/pipeline/make.rs b/crates/larp-gpu/src/pipeline/make.rs
index 4bf6d3b..66cadbe 100644
--- a/crates/larp-gpu/src/pipeline/make.rs
+++ b/crates/larp-gpu/src/pipeline/make.rs
@@ -35,6 +35,8 @@ use std::sync::atomic::{AtomicBool, AtomicU8, AtomicU64, AtomicUsize, Ordering};
 use std::sync::{Arc, Condvar, Mutex, OnceLock};
 use std::time::{Duration, Instant};
 
+pub(super) mod prefetch;
+
 use super::Shader;
 use super::host::{GraphicsState, HostPipeline};
 
@@ -48,6 +50,7 @@ pub(crate) struct Pending {
     key: String,
     /// The frame a draw or dispatch first asked for it in ([`first_ask`]).
     asked: AtomicU64,
+    first_use: prefetch::FirstUse,
     /// It was made with nothing asking for it and released
     /// ([`Pending::make`]): the title's creation of it queues it no more
     /// ([`queue`]), the first draw or dispatch with it does.
@@ -82,6 +85,7 @@ impl Pending {
             made: OnceLock::new(),
             key,
             asked: AtomicU64::new(u64::MAX),
+            first_use: prefetch::FirstUse::default(),
             warmed: AtomicBool::new(false),
             #[cfg(feature = "diagnostics")]
             dropped: Mutex::new(None),
@@ -101,6 +105,7 @@ impl Pending {
             made: OnceLock::new(),
             key: quad_key(&base.key),
             asked: AtomicU64::new(u64::MAX),
+            first_use: prefetch::FirstUse::default(),
             warmed: AtomicBool::new(false),
             #[cfg(feature = "diagnostics")]
             dropped: Mutex::new(None),
@@ -122,6 +127,12 @@ impl Pending {
     /// ([`start`]): an ask before the choice is seen by it, and one after
     /// finds the pipeline not queued.
     fn make(&self) {
+        self.make_inner(false);
+    }
+
+    // A lookahead claim is outside the startup queue. It needs the live
+    // graphics object even on a disk hit, and must not cache a failed guess.
+    fn make_inner(&self, speculative: bool) {
         if self.made.get().is_some() {
             return;
         }
@@ -165,7 +176,7 @@ impl Pending {
         // drawn whole with its base pipeline until then ([`ready`]), which
         // shows (dithered clouds flickering).
         let keep_quad = !compute && keeps_quad_variant(self.base.is_some(), DRAWN_COMMIT_LOW.load(Ordering::Relaxed));
-        let keep_resident = compute || keep_quad || keep_graphics_pipelines() || keep_drawn;
+        let keep_resident = compute || keep_quad || speculative || keep_graphics_pipelines() || keep_drawn;
         let warming = self.needs_blob_only(keep_resident);
         let (mut made, passed) = super::blobs::unless_on_disk(warming, host);
         if passed {
@@ -177,13 +188,24 @@ impl Pending {
             }
             made = host();
         }
+        if speculative && made.is_none() {
+            // A concurrent draw observed MAKING and will be waiting on DONE.
+            // Retry its real request before publishing any failure.
+            if prefetch::release_failed(self) {
+                return;
+            }
+            made = host();
+        }
         if made.is_none() || !self.release_if_unasked(keep_resident) {
             let kept = if compute { &KEPT_COMPUTE } else { &KEPT_FOR_DRAWS };
             let prev = kept.fetch_add(u64::from(made.is_some()), Ordering::Relaxed);
             if (keep_drawn || keep_quad) && made.is_some() && (prev + 1).is_multiple_of(DRAWN_COMMIT_CHECK_STRIDE) {
                 refresh_drawn_commit_guard();
             }
-            let _ = self.made.set(made);
+            let sample = made.is_some() && !compute && prefetch::enabled();
+            if self.made.set(made).is_ok() && sample {
+                prefetch::completed(self);
+            }
         } else {
             RELEASED.fetch_add(1, Ordering::Relaxed);
             drop(made);
@@ -501,6 +523,9 @@ pub(crate) fn ready(p: &Arc<Pending>) -> Option<&HostPipeline> {
         if !p.computes() {
             // The next start keeps it resident once made ([`drawn_before`]).
             super::created::note_drawn(&p.key);
+            if prefetch::enabled() {
+                prefetch::first_ask(p);
+            }
         }
     }
     if p.made.get().is_none() {
'@
        }
        666 = @{
            Index = @'
100644 4899abe4800ef96bebf2aae58741faa27ece3f0a 1	crates/larp-formats/src/bcpack.rs
100644 74f2a0bb289b0ca8bc1e6413fafb0d2045c5a415 2	crates/larp-formats/src/bcpack.rs
100644 d6a268e7ee2eee6909b8c4b62fcbfa63404fabbc 3	crates/larp-formats/src/bcpack.rs
'@
            Reason = 'Use the strip decoder, which supersedes the upstream whole-output BCPack scratch buffer.'
            UseIncoming = $true
        }
        1413 = @{
            Index = @'
100644 43be39c3c30635e86ae06f373f9a8ff6ab1aa348 1	crates/larp-gpu/src/pipeline/make.rs
100644 3a9ec55c4154c8632a29df1fc05ff99b7841a7bb 2	crates/larp-gpu/src/pipeline/make.rs
100644 33064a4c82bf6e9d313a756f5c1d7da3d68053d8 3	crates/larp-gpu/src/pipeline/make.rs
'@
            Reason = 'Keep the writer budget, lookahead retries, quad-mask residency and upstream telemetry.'
            Patch = @'
diff --git a/crates/larp-gpu/src/pipeline/make.rs b/crates/larp-gpu/src/pipeline/make.rs
--- a/crates/larp-gpu/src/pipeline/make.rs
+++ b/crates/larp-gpu/src/pipeline/make.rs
@@ -158,10 +158,12 @@ impl Pending {
         };
         // A graphics pipeline nothing has asked for is made only for its
         // blob (released below), so not at all when its blob is there
-        // already (`super::blobs::unless_on_disk`): at a start after the
-        // first, the listed ones were all read and created from their blobs
-        // and released again, 102,687 in 43 to 47 s of the menu's hold
-        // (two runs: 17 GB of blobs read). A draw asking for it
+        // already (`super::blobs::unless_on_disk`), nor when the writer's
+        // byte budget is full (`super::blobs::budget_has_room`) so workers
+        // do not compile PSOs whose blobs would immediately be dropped: at a
+        // start after the first, the listed ones were all read and created
+        // from their blobs and released again, 102,687 in 43 to 47 s of the
+        // menu's hold (two runs: 17 GB of blobs read). A draw asking for it
         // since makes it now; one asking later finds it released.
         // In resident mode an existing blob must still become a live D3D12
         // object during warmup, including for a quad-mask variant. Graphics
@@ -177,17 +179,16 @@ impl Pending {
         // shows (dithered clouds flickering).
         let keep_quad = !compute && keeps_quad_variant(self.base.is_some(), DRAWN_COMMIT_LOW.load(Ordering::Relaxed));
         let keep_resident = compute || speculative || keep_quad || keep_graphics_pipelines() || keep_drawn;
-        let warming = self.needs_blob_only(keep_resident);
-        let (mut made, passed) = super::blobs::unless_on_disk(warming, host);
-        if passed {
-            if self.release_if_unasked(keep_resident) {
-                let (lock, done) = &DONE;
-                let _held = lock.lock().unwrap_or_else(|e| e.into_inner());
-                done.notify_all();
-                return;
-            }
-            made = host();
-        }
+        let Some(mut made) = self.compile_or_skip_warmup(
+            keep_resident,
+            super::blobs::budget_has_room,
+            host,
+        ) else {
+            let (lock, done) = &DONE;
+            let _held = lock.lock().unwrap_or_else(|e| e.into_inner());
+            done.notify_all();
+            return;
+        };
         if speculative && made.is_none() {
             // A concurrent draw observed MAKING and will be waiting on DONE.
             // Retry its real request before publishing any failure.
@@ -246,6 +247,32 @@ impl Pending {
         !keep_resident && self.asked.load(Ordering::Relaxed) == u64::MAX
     }
 
+    /// Runs `host` (skipping disk-cached warm-ups via `unless_on_disk`), or
+    /// returns `None` without compiling when a blob-only warm-up sees the
+    /// writer queue byte budget is already saturated.
+    fn compile_or_skip_warmup<T>(
+        &self,
+        keep_resident: bool,
+        budget_has_room: impl FnOnce() -> bool,
+        host: impl Fn() -> Option<T>,
+    ) -> Option<Option<T>> {
+        let mut warming = self.needs_blob_only(keep_resident);
+        if warming && !budget_has_room() {
+            if self.release_if_unasked(keep_resident) {
+                return None;
+            }
+            warming = false;
+        }
+        let (mut made, passed) = super::blobs::unless_on_disk(warming, &host);
+        if passed {
+            if self.release_if_unasked(keep_resident) {
+                return None;
+            }
+            made = host();
+        }
+        Some(made)
+    }
+
     /// Whether it is a compute pipeline.
     fn computes(&self) -> bool {
         matches!(self.shaders.as_slice(), [only] if only.stage == "compute")
@@ -2236,4 +2263,99 @@ mod tests {
         let added = BLOCKED_US.load(Ordering::Relaxed).saturating_sub(before);
         assert!(added >= 10_000, "only {added} us of a >=20 ms wait counted");
     }
+
+    #[test]
+    fn saturated_blob_budget_skips_blob_only_warmup_without_blocking_draw_requests() {
+        // 1. Blob-only warm-up skips compiling when the writer budget is saturated
+        //    and resets to NOT_QUEUED so a later draw can still request it.
+        let warmup = pending("pixel", "warmup_only");
+        warmup.queue_state.store(MAKING, Ordering::Relaxed);
+        let compiles = AtomicUsize::new(0);
+        let skipped = warmup.compile_or_skip_warmup(false, || false, || {
+            compiles.fetch_add(1, Ordering::Relaxed);
+            Some("compiled")
+        });
+        assert_eq!(skipped, None);
+        assert_eq!(compiles.load(Ordering::Relaxed), 0);
+        assert!(warmup.warmed.load(Ordering::Relaxed));
+        assert_eq!(warmup.queue_state.load(Ordering::Relaxed), NOT_QUEUED);
+
+        // Once a draw asks for that skipped pipeline, it compiles even while the
+        // writer budget stays saturated.
+        warmup.asked.store(42, Ordering::Relaxed);
+        let mut queue = Queue::new();
+        assert_eq!(queue.push(&warmup, REQUESTED), Some(true));
+        let popped = queue.pop().expect("draw-requested pipeline must be poppable");
+        let built = popped.compile_or_skip_warmup(false, || false, || {
+            compiles.fetch_add(1, Ordering::Relaxed);
+            Some("compiled")
+        });
+        assert_eq!(built, Some(Some("compiled")));
+        assert_eq!(compiles.load(Ordering::Relaxed), 1);
+
+        // 2. When the writer budget has room, blob-only warm-up compiles normally.
+        let with_room = pending("pixel", "with_room");
+        with_room.queue_state.store(MAKING, Ordering::Relaxed);
+        let room_compiles = AtomicUsize::new(0);
+        let room_built = with_room.compile_or_skip_warmup(
+            false,
+            super::super::blobs::budget_has_room,
+            || {
+                room_compiles.fetch_add(1, Ordering::Relaxed);
+                Some("compiled")
+            },
+        );
+        assert_eq!(room_built, Some(Some("compiled")));
+        assert_eq!(room_compiles.load(Ordering::Relaxed), 1);
+
+        // 3. Draw-requested and resident pipelines never block on or consult the
+        //    writer byte budget.
+        let draw_requested = pending("pixel", "draw_requested");
+        draw_requested.asked.store(7, Ordering::Relaxed);
+        draw_requested.queue_state.store(MAKING, Ordering::Relaxed);
+        let draw_compiles = AtomicUsize::new(0);
+        let draw_built = draw_requested.compile_or_skip_warmup(
+            false,
+            || -> bool { panic!("draw-requested pipeline must not consult writer budget") },
+            || {
+                draw_compiles.fetch_add(1, Ordering::Relaxed);
+                Some("compiled")
+            },
+        );
+        assert_eq!(draw_built, Some(Some("compiled")));
+        assert_eq!(draw_compiles.load(Ordering::Relaxed), 1);
+
+        let resident = pending("pixel", "resident");
+        resident.queue_state.store(MAKING, Ordering::Relaxed);
+        let resident_compiles = AtomicUsize::new(0);
+        let resident_built = resident.compile_or_skip_warmup(
+            true,
+            || -> bool { panic!("resident pipeline must not consult writer budget") },
+            || {
+                resident_compiles.fetch_add(1, Ordering::Relaxed);
+                Some("compiled")
+            },
+        );
+        assert_eq!(resident_built, Some(Some("compiled")));
+        assert_eq!(resident_compiles.load(Ordering::Relaxed), 1);
+
+        // 4. Racing draw ask arriving before release_if_unasked still compiles.
+        let racing = pending("pixel", "racing");
+        racing.queue_state.store(MAKING, Ordering::Relaxed);
+        let racing_compiles = AtomicUsize::new(0);
+        let racing_built = racing.compile_or_skip_warmup(
+            false,
+            || {
+                racing.asked.store(99, Ordering::Relaxed);
+                false
+            },
+            || {
+                racing_compiles.fetch_add(1, Ordering::Relaxed);
+                Some("compiled")
+            },
+        );
+        assert_eq!(racing_built, Some(Some("compiled")));
+        assert_eq!(racing_compiles.load(Ordering::Relaxed), 1);
+        assert!(!racing.warmed.load(Ordering::Relaxed));
+    }
 }
'@
        }
        763 = @{
            Index = @'
100644 74580bcbf8c79c79b26dec34311040a140a8ff40 1	crates/larp-hle/src/modules/apu.rs
100644 7ccd5be9b07a7b2d6bc2b24ba8d182d260e77f04 2	crates/larp-hle/src/modules/apu.rs
100644 86c94e91fb85b16c946dbf205ef1f9f868f91d77 3	crates/larp-hle/src/modules/apu.rs
100644 cf22e48541a1c2a96c108e6bc86e0605ffe801f9 1	crates/larp-hle/src/modules/audio.rs
100644 f20d7123c457dc6ce841d28783702555fec131bc 2	crates/larp-hle/src/modules/audio.rs
100644 9eb3d8cab92482a8f95c7512b3bbd343a7b54b1e 3	crates/larp-hle/src/modules/audio.rs
'@
            Reason = 'Combine the audio pools and denormal handling with the newer scratch buffers and decoder wakeup.'
            Patch = @'
diff --git a/crates/larp-hle/src/modules/apu.rs b/crates/larp-hle/src/modules/apu.rs
index 7ccd5be..dc033db 100644
--- a/crates/larp-hle/src/modules/apu.rs
+++ b/crates/larp-hle/src/modules/apu.rs
@@ -142,8 +142,21 @@ pub struct Connection {
     state: Mutex<State>,
 }
 
+/// Commands run on the title's audio thread, which has a block to fill
+/// every few milliseconds: nothing on their way allocates or frees. The
+/// process heap is one lock shared with every thread (the GPU's submission
+/// threads among them, which allocate all the time), and its operations
+/// take longer the more a long session has fragmented it: an allocation
+/// per packet had the audio thread waiting on that lock until it missed
+/// its blocks, and the sound crackled after 20 to 30 minutes of play. So
+/// decoding goes through one scratch buffer, and a deactivated stream is
+/// kept (with its decoder's and converter's memory) for the next
+/// activation of its channels.
 struct State {
     streams: Vec<Option<Stream>>,
+    /// Deactivated streams, for the next activations.
+    spare: Vec<Stream>,
+    /// Decoded frames of the packet at hand ([`MAX_FRAMES`] stereo).
     /// Results not yet dequeued, per stream.
     queued: Vec<u32>,
     results: VecDeque<ApuResult>,
@@ -220,8 +233,10 @@ pub extern "system" fn XApuConnect(
         chunk: input.frames_per_output as usize,
         state: Mutex::new(State {
             streams: (0..streams).map(|_| None).collect(),
+            spare: Vec::with_capacity(streams),
             queued: vec![0; streams],
-            results: VecDeque::new(),
+            // Room for every command the streams may have queued.
+            results: VecDeque::with_capacity(streams * input.commands_per_stream as usize),
             commands: 0,
             dequeued: 0,
             pcm_scratch: Vec::new(),
@@ -284,16 +299,22 @@ pub extern "system" fn XApuEnqueueCommand(
         input_length: 0,
         input: std::ptr::null(),
     };
-    let state_ref = &mut *state;
-    let slot = &mut state_ref.streams[stream];
+    let State { streams, spare, pcm_scratch, .. } = &mut *state;
+    let slot = &mut streams[stream];
     match id.kind {
         ACTIVATE => {
             // SAFETY: an activate command is this struct.
             let activate = unsafe { command.cast::<Activate>().read_unaligned() };
             let (channels, start_pitch) = (activate.channels, activate.start_pitch);
             tracing::debug!(stream, channels, process = connection.process, "audio stream activated");
+            let kept = spare.iter().rposition(|s| s.channels() == channels as usize);
             result.error = if slot.is_some() {
                 ALREADY_ACTIVE
+            } else if let Some(at) = kept {
+                let mut s = spare.swap_remove(at);
+                s.restart(start_pitch);
+                *slot = Some(s);
+                S_OK
             } else {
                 match Stream::new(connection.process, channels, start_pitch) {
                     Some(s) => {
@@ -308,7 +329,9 @@ pub extern "system" fn XApuEnqueueCommand(
             };
         }
         DEACTIVATE => {
-            *slot = None;
+            if let Some(s) = slot.take() {
+                spare.push(s);
+            }
             #[cfg(feature = "diagnostics")]
             opus_log(handle, stream, None);
         }
@@ -323,9 +346,9 @@ pub extern "system" fn XApuEnqueueCommand(
             let command = unsafe { command.cast::<Process>().read_unaligned() };
             match slot {
                 Some(Stream { decoder: Some(d), converter: None, .. }) => {
-                    process(d, connection.options, &command, &mut state_ref.pcm_scratch, &mut result);
+                    process(d, connection.options, &command, pcm_scratch, &mut result);
                 }
-                Some(s) => s.convert(connection, &command, &mut state_ref.pcm_scratch, &mut result),
+                Some(s) => s.convert(connection, &command, pcm_scratch, &mut result),
                 None => result.error = INVALID_STREAM,
             }
             #[cfg(feature = "diagnostics")]
@@ -404,6 +427,26 @@ impl Stream {
         Some(Stream { decoder, converter })
     }
 
+    /// The channels it was activated with.
+    fn channels(&self) -> usize {
+        match (&self.decoder, &self.converter) {
+            (Some(d), _) => d.channels(),
+            (None, Some(c)) => c.channels,
+            (None, None) => 0,
+        }
+    }
+
+    /// A kept stream as a new activation would make it: both reset, the
+    /// converter at `start_pitch`, their memory kept.
+    fn restart(&mut self, start_pitch: f32) {
+        if let Some(d) = &mut self.decoder {
+            let _ = d.reset_state();
+        }
+        if let Some(c) = &mut self.converter {
+            c.restart(start_pitch);
+        }
+    }
+
     /// Back to as activated: the decoder and the converter, or with
     /// `XApuCommandOptions::Decoder` the decoder only.
     fn reset(&mut self, decoder_only: bool) {
@@ -555,10 +598,15 @@ impl Converter {
     }
 
     fn reset(&mut self) {
-        self.pitch = self.start_pitch;
+        self.restart(self.start_pitch);
+    }
+
+    /// As new at `start_pitch`, keeping the memory of its buffers.
+    fn restart(&mut self, start_pitch: f32) {
+        let fresh = Converter::new(self.channels, start_pitch);
+        (self.start_pitch, self.pitch, self.pos) = (fresh.start_pitch, fresh.pitch, fresh.pos);
         self.input.clear();
         self.input_head = 0;
-        self.pos = 0.0;
         self.output.clear();
     }
 
@@ -895,6 +943,50 @@ mod tests {
         }
     }
 
+    /// A deactivated stream is kept and given to the next activation of its
+    /// channels, which finds it as a new one: nothing kept from before, at
+    /// its own start pitch.
+    #[test]
+    fn a_kept_stream_starts_as_new() {
+        let (handle, base) = connect(CONVERT_PCM, 256, 0);
+        let frames = 200usize;
+        let samples: Vec<f32> = (0..frames).flat_map(|i| [i as f32, -(i as f32)]).collect();
+        // SAFETY: inside the connection memory.
+        unsafe { std::ptr::copy_nonoverlapping(samples.as_ptr().cast::<u8>(), base, samples.len() * 4) };
+        let command = Process {
+            id: id(PROCESS, 0),
+            pitch_ramp: 0.0,
+            target_pitch: 1.0,
+            first_frame: 0,
+            frame_count: frames as u32,
+            input_length: (samples.len() * 4) as u32,
+            input: base,
+            output_length: 256 * 2 * 4,
+            output: base.wrapping_add(0x1_0000),
+        };
+        // Left holding converted frames and its pitch at 1.
+        let start = activate(0, 2, 0.5);
+        let error = run(handle, (&raw const start).cast()).error;
+        assert_eq!(error, S_OK);
+        run(handle, (&raw const command).cast());
+        let stop = id(DEACTIVATE, 0);
+        let error = run(handle, (&raw const stop).cast()).error;
+        assert_eq!(error, S_OK);
+        // SAFETY: a connection from `connect`.
+        assert_eq!(lock(unsafe { &*handle }).spare.len(), 1);
+
+        let again = activate(0, 2, 1.0);
+        let error = run(handle, (&raw const again).cast()).error;
+        assert_eq!(error, S_OK);
+        // SAFETY: as above.
+        assert_eq!(lock(unsafe { &*handle }).spare.len(), 0, "the kept stream was taken");
+        let first = run(handle, (&raw const command).cast());
+        let (given, data) = (first.frames, first.state_data);
+        assert_eq!(given, 0);
+        assert_eq!(data & 0xffff, 199, "as a new stream at pitch 1: nothing from before");
+        assert_eq!(XApuDisconnect(handle), S_OK);
+    }
+
     /// Opus decoded and converted at pitch 2: half the frames, in outputs.
     #[test]
     fn decoded_opus_converts_at_its_pitch() {
diff --git a/crates/larp-hle/src/modules/audio.rs b/crates/larp-hle/src/modules/audio.rs
index 2a7d7f6..75cc33e 100644
--- a/crates/larp-hle/src/modules/audio.rs
+++ b/crates/larp-hle/src/modules/audio.rs
@@ -511,6 +511,13 @@ pub extern "system" fn AcpHalAllocateShapeContexts(contexts: *mut ShapeContexts)
     let mut xma = XMA.write().unwrap_or_else(|e| e.into_inner());
     xma.array = arrays[4] as usize;
     xma.slots = (0..counts[4]).map(|_| Slot::default()).collect();
+    drop(xma);
+    // Every voice's buffers, made now rather than as the voices play.
+    let mut spare = lock(&BUFFERS);
+    spare.reserve(counts[4] as usize);
+    while spare.len() < counts[4] as usize {
+        spare.push((VecDeque::with_capacity(2 * VOICE_SAMPLES), Vec::with_capacity(2 * xma::FRAME_SAMPLES)));
+    }
     S_OK
 }
 
@@ -622,11 +629,41 @@ fn resume_carry(context: ContextWords, channels: usize, rate: u32) -> Option<xma
     decoder.resume(&carry).then_some(decoder)
 }
 
+/// The sample buffers of disabled voices, for the next ones enabled.
+/// Voices are enabled and disabled by the title's audio thread and fed by
+/// the decoder's, both on a deadline: neither allocates or frees for a
+/// voice once there are buffers (the process heap's lock is every
+/// thread's, and a long session makes it slow to get; see `apu`'s
+/// `State`).
+static BUFFERS: Mutex<Vec<(VecDeque<i16>, Vec<i16>)>> = Mutex::new(Vec::new());
+
+/// Room for a frame and a block on their way out, per channel.
+const VOICE_SAMPLES: usize = 2 * (xma::FRAME_SAMPLES + SAMPLES_PER_BLOCK);
+
+fn take_buffers() -> (VecDeque<i16>, Vec<i16>) {
+    lock(&BUFFERS).pop().unwrap_or_else(|| {
+        (VecDeque::with_capacity(2 * VOICE_SAMPLES), Vec::with_capacity(2 * xma::FRAME_SAMPLES))
+    })
+}
+
+fn give_buffers(mut pcm: VecDeque<i16>, mut frame: Vec<i16>) {
+    pcm.clear();
+    frame.clear();
+    let mut spare = lock(&BUFFERS);
+    // (Room for every voice was made with the context array.)
+    if spare.len() < spare.capacity() {
+        spare.push((pcm, frame));
+    } else {
+        drop(spare);
+        drop((pcm, frame));
+    }
+}
+
 struct Voice {
     decoder: Option<xma::Decoder>,
     pcm: VecDeque<i16>,
     /// Persistent scratch buffers reused across decoded frames and flushes.
-    scratch: Vec<i16>,
+    frame: Vec<i16>,
     frame_buf: Vec<u8>,
     /// Samples per channel still to drop (start or loop subframe skips).
     skip: usize,
@@ -832,10 +869,20 @@ impl Xma {
         if decoder.is_some() {
             tracing::debug!(index, "XMA voice goes on from its overlap buffer");
         }
+        // (A voice enabled again without being disabled gives its own.)
+        let (pcm, frame) = match voice.take() {
+            Some(old) => {
+                let (mut pcm, mut frame) = (old.pcm, old.frame);
+                pcm.clear();
+                frame.clear();
+                (pcm, frame)
+            }
+            None => take_buffers(),
+        };
         *voice = Some(Voice {
             decoder,
-            pcm: VecDeque::with_capacity(xma::FRAME_SAMPLES * channels),
-            scratch: Vec::with_capacity(xma::FRAME_SAMPLES * channels),
+            pcm,
+            frame,
             frame_buf: Vec::with_capacity(xma::PACKET_BYTES),
             skip: words.field(1, 24, 3) as usize * xma::SUBFRAME_SAMPLES,
             ended: false,
@@ -883,6 +930,7 @@ impl Xma {
             input_bits = words.field(0, 0, 12) * xma::PACKET_BYTES as u32 * 8,
             "XMA voice disabled"
         );
+        give_buffers(voice.pcm, voice.frame);
     }
 
     /// Moves the title's read block on, which frees output space.
@@ -1048,9 +1096,9 @@ fn decode(context: &mut DecoderContext<'_>, voice: &mut Voice) -> bool {
             if let Some(decoder) = &mut voice.decoder
                 && !save_carry(context.words, decoder)
             {
-                voice.scratch.clear();
-                decoder.flush(&mut voice.scratch);
-                voice.pcm.extend(&voice.scratch);
+                voice.frame.clear();
+                decoder.flush(&mut voice.frame);
+                voice.pcm.extend(&voice.frame);
             }
             voice.ended = true;
             voice.trace.ended_ms = Some(voice.trace.since.elapsed().as_millis());
@@ -1080,9 +1128,9 @@ fn decode(context: &mut DecoderContext<'_>, voice: &mut Voice) -> bool {
         return true;
     };
     let decoder = voice.decoder.get_or_insert_with(|| xma::Decoder::new(channels, context.rate()));
-    voice.scratch.clear();
+    voice.frame.clear();
     voice.trace.frames += 1;
-    if let Err(e) = decoder.decode(&voice.frame_buf, frame.bits, &mut voice.scratch) {
+    if let Err(e) = decoder.decode(&voice.frame_buf, frame.bits, &mut voice.frame) {
         voice.trace.bad_frames += 1;
         if voice.trace.bad_frames <= 2 {
             tracing::debug!(
@@ -1103,7 +1151,7 @@ fn decode(context: &mut DecoderContext<'_>, voice: &mut Voice) -> bool {
     let looping = loops > 0 && ends_loop;
     if looping {
         let keep = (context.field(1, 12, 2) as usize + 1) * xma::SUBFRAME_SAMPLES * channels;
-        voice.scratch.truncate(keep);
+        voice.frame.truncate(keep);
         next = context.field(3, 0, 26) as usize;
         if loops != 255 {
             context.set_field(0, 12, 8, loops - 1);
@@ -1111,9 +1159,9 @@ fn decode(context: &mut DecoderContext<'_>, voice: &mut Voice) -> bool {
     }
     // What is still to skip is this frame's (the stream's first, or a
     // loop's first when it is its last too).
-    let skip = (voice.skip * channels).min(voice.scratch.len());
+    let skip = (voice.skip * channels).min(voice.frame.len());
     voice.skip -= skip / channels;
-    voice.pcm.extend(&voice.scratch[skip..]);
+    voice.pcm.extend(&voice.frame[skip..]);
     if looping {
         // The loop's own skip is of its first frame, decoded next: not of
         // this one, its last.
@@ -1228,6 +1276,8 @@ fn wake_decoder() {
         std::thread::Builder::new()
             .name("larp XMA decoder".into())
             .spawn(move || {
+                // Flush denormals from fading voices.
+                super::float_mode::console_float_mode();
                 #[cfg(windows)]
                 if priority != 0 {
                     use windows_sys::Win32::System::Threading::{GetCurrentThread, SetThreadPriority};
@@ -1776,6 +1826,44 @@ mod tests {
         assert_eq!(live.field(0, 27, 5), 2);
     }
 
+    /// A voice enabled again (without a disable between) starts with its own
+    /// buffers emptied, not new ones; disabled, it gives them back emptied.
+    #[test]
+    fn xma_reenabled_voices_reuse_cleared_buffers() {
+        let _serial = lock(&CONTEXT_TESTS);
+        let mut words = [0u32; 16];
+        let state = Xma { array: words.as_mut_ptr() as usize, slots: vec![Slot::default()] };
+        // 48 kHz mono.
+        state.context(0).unwrap().set(1, 3 << 27);
+        let held = |state: &Xma| {
+            let voice = lock(&state.slots[0].voice);
+            let v = voice.as_ref().unwrap();
+            (v.pcm.len(), v.frame.len(), v.pcm.capacity(), v.frame.as_ptr() as usize)
+        };
+
+        state.enable(0);
+        {
+            let mut voice = lock(&state.slots[0].voice);
+            let v = voice.as_mut().unwrap();
+            v.pcm.extend([1i16; 300]);
+            v.frame.extend([2i16; 300]);
+        }
+        let (_, _, pcm_room, frame_at) = held(&state);
+
+        state.enable(0);
+        let (pcm, frame, room, at) = held(&state);
+        assert_eq!((pcm, frame), (0, 0), "old samples are gone");
+        assert_eq!((room, at), (pcm_room, frame_at), "the same buffers, not new ones");
+
+        // (Room in the pool, as the context array makes it.)
+        lock(&BUFFERS).reserve(1);
+        state.disable(0);
+        assert!(lock(&state.slots[0].voice).is_none());
+        let spare = lock(&BUFFERS);
+        let back = spare.iter().find(|(_, f)| f.as_ptr() as usize == frame_at);
+        assert!(back.is_some_and(|(p, f)| p.is_empty() && f.is_empty()), "given back emptied");
+    }
+
     #[test]
     fn xma_publication_uses_the_live_read_position() {
         let _serial = lock(&CONTEXT_TESTS);
@@ -1833,7 +1921,7 @@ mod tests {
         Voice {
             decoder: None,
             pcm: std::iter::repeat_n(0, blocks * SAMPLES_PER_BLOCK).collect(),
-            scratch: Vec::new(),
+            frame: Vec::new(),
             frame_buf: Vec::new(),
             skip: 0,
             ended: true,
@@ -2181,7 +2269,7 @@ mod tests {
         let mut voice = Voice {
             decoder: None,
             pcm: VecDeque::new(),
-            scratch: Vec::new(),
+            frame: Vec::new(),
             frame_buf: Vec::new(),
             skip: 0,
             ended: false,
@@ -2253,7 +2341,7 @@ mod tests {
         let mut voice = Voice {
             decoder: None,
             pcm: VecDeque::new(),
-            scratch: Vec::new(),
+            frame: Vec::new(),
             frame_buf: Vec::new(),
             skip: 0,
             ended: false,
@@ -2410,7 +2498,7 @@ mod tests {
         let mut voice = Voice {
             decoder: None,
             pcm,
-            scratch: Vec::new(),
+            frame: Vec::new(),
             frame_buf: Vec::new(),
             skip: 0,
             ended: true,
'@
        }
        1552 = @{
            Index = @'
100644 e3c41539638be6fff1b3b93eea8964aed24456a9 1	crates/larp-gpu/src/pipeline/make.rs
100644 0076eab3fd33fb8f4a38f5aef84288eb74e6a7cd 2	crates/larp-gpu/src/pipeline/make.rs
100644 5a6d658e0ca988b2c3ff77c58c19e77095f0eaf4 3	crates/larp-gpu/src/pipeline/make.rs
'@
            Reason = 'Keep periodic wait statistics and the upstream full-duration blocked-time counter.'
            Patch = @'
diff --git a/crates/larp-gpu/src/pipeline/make.rs b/crates/larp-gpu/src/pipeline/make.rs
index 0076eab..ca543c7 100644
--- a/crates/larp-gpu/src/pipeline/make.rs
+++ b/crates/larp-gpu/src/pipeline/make.rs
@@ -788,6 +788,26 @@ fn blocked_ms() -> f64 {
     BLOCKED_US.load(Ordering::Relaxed) as f64 / 1e3
 }
 
+/// Since the last [`since_report`]: waits in [`wait_for`] ended, their
+/// microseconds, and the longest one's (each title thread's wait counts).
+static WAITED: [AtomicU64; 3] = [const { AtomicU64::new(0) }; 3];
+/// Library loads and compiles at the last [`since_report`].
+static MADE_AT_REPORT: AtomicU64 = AtomicU64::new(0);
+
+/// Pipelines made (loaded or compiled) and the waits for them since the
+/// last call: `[made, waits, waited_us, longest_us]`. For the stats line
+/// every 5 s: a frame over 50 ms beside a wait says the pipeline is why.
+pub(crate) fn since_report() -> [u64; 4] {
+    let made = made_so_far();
+    let before = MADE_AT_REPORT.swap(made, Ordering::Relaxed);
+    [
+        made.saturating_sub(before),
+        WAITED[0].swap(0, Ordering::Relaxed),
+        WAITED[1].swap(0, Ordering::Relaxed),
+        WAITED[2].swap(0, Ordering::Relaxed),
+    ]
+}
+
 /// Waits for `p` until it is made: on this thread if no worker has taken
 /// it, else until the worker is done. The watchdog is fed meanwhile
 /// ([`feeder`]).
@@ -846,7 +866,11 @@ fn wait_for(p: &Arc<Pending>, frame: u64) {
         }
     }
     let waited = started.elapsed();
-    BLOCKED_US.fetch_add(waited.as_micros() as u64, Ordering::Relaxed);
+    let us = waited.as_micros() as u64;
+    BLOCKED_US.fetch_add(us, Ordering::Relaxed);
+    WAITED[0].fetch_add(1, Ordering::Relaxed);
+    WAITED[1].fetch_add(us, Ordering::Relaxed);
+    WAITED[2].fetch_max(us, Ordering::Relaxed);
     if long_in_play(waited, holding_input()) {
         // Said for the first 16 and then at each power of two: which pipeline
         // a frame of the world stood for, and whether this thread made it.
'@
        }
        432 = @{
            Index = @'
100644 53763bb8e5387ce8fe8797e0772283092bea3444 1	crates/larp-shader/src/emit/by_hash.rs
100644 e63b9129c7d296dc37236fffd929dfcd321f358e 2	crates/larp-shader/src/emit/by_hash.rs
100644 3a7ecc1deb1f389d590dfe1c3b1dc54fb82c43f2 3	crates/larp-shader/src/emit/by_hash.rs
100644 d04461b69e3149eae3e4533d851849d941340a27 1	crates/larp-shader/src/emit/by_hash/whole.rs
100644 ff77b26dea18cf5b09441fd8ea090522f50f2b96 2	crates/larp-shader/src/emit/by_hash/whole.rs
100644 8c7efcafccc12841387802d6956d38fad6afdc5a 3	crates/larp-shader/src/emit/by_hash/whole.rs
'@
            Reason = 'Preserve upstream shader rules and tests while moving the tiled shadow programs to the exact translation.'
            Patch = @'
diff --git a/crates/larp-shader/src/emit/by_hash.rs b/crates/larp-shader/src/emit/by_hash.rs
index e63b912..04f406b 100644
--- a/crates/larp-shader/src/emit/by_hash.rs
+++ b/crates/larp-shader/src/emit/by_hash.rs
@@ -416,6 +416,28 @@ pub(super) fn current_lowering() -> Lowering {
 /// another form with it and stays as it was.
 pub(super) const STRIPPED_GONE: &[u64] = include!("by_hash/stripped_gone.rs");
 
+/// Programs of [`STRIPPED_GONE`] whose stripped forms also leave out the cautious half of the
+/// stall guard (`ir::loops_open`): the tiled shadow programs, which keep skips to it and fall
+/// to the approximate local-waves form with them (5 each in the first three). Their marks already end every loop
+/// of a region for a wave with no lane left. Keyed by hash so that the water program the guard
+/// was written for (CS_TransmissionVolumetrics_Tiled, dark 8 x 8 slabs without it) keeps it.
+pub(super) const LOOPS_OPEN: &[u64] = &[
+    0xd7db57731ada919b, // CS_ShadowRenderTiledCascadesAlphaPPPC
+    0xb4b0427232707598, // CS_ShadowRenderTiledMiscHairPPPC
+    0xabd7a22106898c66, // CS_ShadowRenderTiledMiscHairAlphaPPPC
+    0xf133e35efed2a48a, // CS_ShadowRenderTiledCascadesAlphaCBPPPC
+    0x20b78ee12ecdb57d, // CS_ShadowRenderTiledCascadesCBPPPC
+    0xce79e9eba7ae0348, // CS_ShadowRenderTiledCascadesPPPC
+    0xfa0bd10a35bfef3c, // CS_ShadowRenderTiledMiscAlphaPPPC
+    0x922e1d0ee1e19a85, // CS_ShadowRenderTiledCascadesAlphaCB
+    0xbe6ce5d849d51127, // CS_ShadowRenderTiledCascadesCB
+];
+
+/// Whether the program in `c` is one of [`LOOPS_OPEN`].
+pub(super) fn loops_open(c: &Container) -> bool {
+    LOOPS_OPEN.contains(&hash(c))
+}
+
 /// Whether the program in `c` is one of [`STRIPPED_GONE`].
 pub(super) fn stripped_gone(c: &Container) -> bool {
     stripped_gone_of(hash(c))
@@ -621,3 +643,48 @@ mod tests {
         }
     }
 }
+
+#[cfg(test)]
+mod loops_open_tests {
+    use super::{LOOPS_OPEN, stripped_gone_of};
+
+    /// The nine tiled shadow programs that leave the cautious stall guard out.
+    const SHADOWS: [u64; 9] = [
+        0xd7db57731ada919b,
+        0xb4b0427232707598,
+        0xabd7a22106898c66,
+        0xf133e35efed2a48a,
+        0x20b78ee12ecdb57d,
+        0xce79e9eba7ae0348,
+        0xfa0bd10a35bfef3c,
+        0x922e1d0ee1e19a85,
+        0xbe6ce5d849d51127,
+    ];
+
+    /// CS_TV_Tiled, the water program the cautious guard was written for.
+    const WATER: u64 = 0x5dc3b25986622949;
+
+    #[test]
+    fn the_table_holds_the_nine_shadow_programs_and_nothing_else() {
+        let mut table = LOOPS_OPEN.to_vec();
+        table.sort_unstable();
+        let mut shadows = SHADOWS.to_vec();
+        shadows.sort_unstable();
+        assert_eq!(table, shadows);
+    }
+
+    #[test]
+    fn every_shadow_program_is_also_stripped_gone() {
+        // The table only narrows STRIPPED_GONE: a program outside it never reaches the guard.
+        for h in SHADOWS {
+            assert!(stripped_gone_of(h), "{h:#018x}");
+        }
+    }
+
+    #[test]
+    fn the_water_program_keeps_the_cautious_guard() {
+        // It is stripped like the shadows, so only this table keeps the guard on for it.
+        assert!(stripped_gone_of(WATER));
+        assert!(!LOOPS_OPEN.contains(&WATER));
+    }
+}
diff --git a/crates/larp-shader/src/emit/by_hash/whole.rs b/crates/larp-shader/src/emit/by_hash/whole.rs
index ff77b26..76891f3 100644
--- a/crates/larp-shader/src/emit/by_hash/whole.rs
+++ b/crates/larp-shader/src/emit/by_hash/whole.rs
@@ -36,58 +36,6 @@
     // 0x7b90).
     (0xbc76_c37f_9fa3_672b, Rule::WaveWide),
     (0x12b0_005a_30bc_18a9, Rule::WaveWide),
-    // The tiled shadow programs (`CS_ShadowRenderTiled*_9945271c`). A thread group is one
-    // tile of the tile list (8 x 16 or 16 x 16 threads: two or four console waves); the code
-    // steers the filtering of a wave's block of pixels by what its 64 lanes hold together,
-    // HLSL's wave operations expanded by the console compiler (addresses of the first of
-    // each kind, in f133e35efed2a48a unless named; each program repeats them per cascade):
-    // - "every lane's three weights are 1.0": `v_cmp_eq_f32` x 3, `s_and_b64`,
-    //   `s_xor_b64 .., exec`, `s_bcnt1_i32_b64` and `s_cselect_b32 .., 0, 1` (0x19c8-0x1a34),
-    //   a scalar that later opens a path for the whole wave (`s_cbranch_vccz` at 0x1eb4); in
-    //   fa0bd10a35bfef3c the count is branched on at once (0x1764-0x179c);
-    // - "every lane holds the first lane's value": `v_readfirstlane_b32`, `v_cmp_eq_f32`,
-    //   `s_xor_b64 .., exec`, `s_bcnt1_i32_b64`, `s_cbranch_scc0` (0x38b8-0x38cc; 0x2554 in
-    //   20b78ee12ecdb57d): unless they do, all the wave's lanes take the wide filter, whose
-    //   result replaces the narrow one's also in the lanes that agreed (0x38d0-0x3ff8);
-    // - "some lane's sample is below 0": `v_cmp_gt_f32`, `s_bcnt1_i32_b64 .., vcc`,
-    //   `s_cbranch_scc0` (0x5c58-0x5c64; 0x40b8 in ce79e9eba7ae0348, 0x42ac in
-    //   fa0bd10a35bfef3c) around code that every lane left in EXEC then runs;
-    // - the wave's least and greatest depth ratio: `v_min_f32` / `v_max_f32` rows,
-    //   `v_permlanex16_b32`, `v_readlane_b32` at lanes 32 and 0 (0x15a74-0x15b1c; 0x11118 in
-    //   20b78ee12ecdb57d), compared to pick one path for the wave;
-    // - "some lane has it set": `s_bcnt1_i32_b64 .., vcc` and `s_cbranch_scc0` before the
-    //   wave's first lane sets bit 14 of the tile's word (0x2949c-0x2957c; 0xf7a8 in
-    //   ce79e9eba7ae0348).
-    // A half-wave deciding these for its 32 lanes gives the two halves of a block different
-    // filters. Not every lane reaches them (pixels off the target are masked at 0x164, lanes
-    // outside a cascade inside its code), and the console waves of a group branch on them
-    // each for itself, so the halves cannot meet at a group barrier either.
-    (0xf133e35efed2a48a, Rule::LanePairs), // CS_ShadowRenderTiledCascadesAlphaCBPPPC
-    (0x20b78ee12ecdb57d, Rule::LanePairs), // CS_ShadowRenderTiledCascadesCBPPPC
-    (0xce79e9eba7ae0348, Rule::LanePairs), // CS_ShadowRenderTiledCascadesPPPC
-    (0xfa0bd10a35bfef3c, Rule::LanePairs), // CS_ShadowRenderTiledMiscAlphaPPPC
-    // The same family without the PPPC paths: CascadesAlphaCB (922e1d0ee1e19a85) and CascadesCB
-    // (be6ce5d849d51127). Like the four above: 8 x 16 threads (two console waves), each lane
-    // two pixels of the tile ([v1,v0] and [v20,v0] in 922e), no LDS, no `s_barrier`, the
-    // waves' only shared store the first lane's tile word. Their wave-wide values are the same
-    // kinds, at the first cascade's copy (922e; be6c):
-    // - "every lane's three weights are 1.0": `v_cmp_eq_f32 .., 1.0` x 3 to
-    //   `s_cselect_b32 s18, 0, 1` (0x1864-0x18c8), made a mask at 0x18e8 and branched on at
-    //   0x1d58 (`s_cbranch_vccz`); be6c, like 20b78ee12ecdb57d, has none;
-    // - "every lane holds the first lane's value": 0x3620-0x3634, the wide filter after it
-    //   0x3638-0x3d60 (only the shadow factor; the colour comes after, 0x3ddc-0x3dec);
-    //   0x2420-0x2434 and 0x2438-0x2b48;
-    // - "some lane's sample is below 0": 0x59a0-0x59ac; 0x47f0-0x47fc;
-    // - the wave's least and greatest depth ratio: 0xace8-0xad98 (`v_readlane_b32` at lanes 32
-    //   and 0, 0xad28-0xad90); 0x8980-0x8a30. It decides whether the second pixel's filter
-    //   (0xae9c-0x14ac8) runs;
-    // - "some lane has it set" before the first lane sets bit 14 of the tile's word:
-    //   0x14ae0-0x14b14, the store at 0x14bc0; 0x11540-0x11574, 0x11620.
-    // Their other first-lane reads are of the tile's record (0x58-0x120 in both), of the
-    // tile's flag loaded at the tile's scalar coordinates (0xae20-0xae84; 0x8ab8-0x8b1c) and
-    // of values made of scalars (0x268, 0x670, 0x3d84; be6c 0x64c, 0x1380, 0x13a4, 0x1de0).
-    (0x922e1d0ee1e19a85, Rule::LanePairs), // CS_ShadowRenderTiledCascadesAlphaCB
-    (0xbe6ce5d849d51127, Rule::LanePairs), // CS_ShadowRenderTiledCascadesCB
     // CS_ProjDecalResolve_Vectorized (64 x 1 x 1: an 8 x 8 pixel tile). 0x398: s80 is the
     // number of lanes inside the target (`s_bcnt1_i32_b64` of EXEC after the bounds test).
     // Each round of the decal loop (0x1c30) takes the lowest decal of every lane's own mask
'@
        }
        1142 = @{
            Index = @'
100644 ea8a4fd668b106021ac167f1f36b0e729e032b76 1	crates/larp-gpu/src/slfg.rs
100644 015ededfee987e12c0a4ccb28b34a13992ebb4dc 2	crates/larp-gpu/src/slfg.rs
100644 4181b621f7fb56a92183050e4ceb54ba5dbff8a3 3	crates/larp-gpu/src/slfg.rs
'@
            Patch = @'
diff --git a/crates/larp-gpu/src/slfg.rs b/crates/larp-gpu/src/slfg.rs
index 015eded..a154b85 100644
--- a/crates/larp-gpu/src/slfg.rs
+++ b/crates/larp-gpu/src/slfg.rs
@@ -50,6 +50,7 @@ use std::sync::atomic::{AtomicBool, AtomicU32, AtomicU64, Ordering::*};
 use std::sync::{Mutex, OnceLock};
 
 use windows::Win32::Graphics::Direct3D12::*;
+use windows::Win32::Graphics::Dxgi::Common::*;
 use windows::Win32::Graphics::Dxgi::*;
 use windows::core::Interface;
 
@@ -726,11 +727,97 @@ static UNTAGGED: AtomicU64 = AtomicU64::new(0);
 static SHOWN: AtomicU64 = AtomicU64::new(0);
 static PRESENTS: AtomicU64 = AtomicU64::new(0);
 
+/// The HUD-free picture in swap-chain coordinates. Each presenter list
+/// slot owns one and reuses it after its previous GPU submission finishes.
+#[derive(Default)]
+pub(crate) struct Hudless {
+    composer: Option<crate::planes::Composer>,
+    output: Option<([u32; 2], DXGI_FORMAT, ID3D12Resource)>,
+}
+
+impl Hudless {
+    /// Apply the scene's crop, placement, exposure and color space exactly
+    /// as in the presented picture. The caller supplies a pixel-readable
+    /// source and submits this list before tagging the result for Streamline.
+    /// The output rests in NON_PIXEL_SHADER_RESOURCE after this recording.
+    #[allow(clippy::too_many_arguments)]
+    pub(crate) fn record(
+        &mut self,
+        host: &crate::host::Host,
+        list: &ID3D12GraphicsCommandList,
+        size: [u32; 2],
+        format: DXGI_FORMAT,
+        output_color_space: DXGI_COLOR_SPACE_TYPE,
+        base: crate::planes::Plane<'_>,
+    ) -> Option<ID3D12Resource> {
+        if self.composer.is_none() {
+            self.composer = Some(crate::planes::Composer::new(&host.device)
+                .inspect_err(|error| once!(warn, %error, "Streamline: could not create the HUD-free composer"))
+                .ok()?);
+        }
+        let state = if self.output.as_ref().is_none_or(|(old_size, old_format, _)| (*old_size, *old_format) != (size, format)) {
+            let mut texture = None;
+            // SAFETY: a new render target owned by this completed list slot.
+            unsafe {
+                host.device.CreateCommittedResource(
+                    &D3D12_HEAP_PROPERTIES { Type: D3D12_HEAP_TYPE_DEFAULT, ..Default::default() },
+                    D3D12_HEAP_FLAG_NONE,
+                    &D3D12_RESOURCE_DESC {
+                        Dimension: D3D12_RESOURCE_DIMENSION_TEXTURE2D,
+                        Width: u64::from(size[0]),
+                        Height: size[1],
+                        DepthOrArraySize: 1,
+                        MipLevels: 1,
+                        Format: format,
+                        SampleDesc: DXGI_SAMPLE_DESC { Count: 1, Quality: 0 },
+                        Flags: D3D12_RESOURCE_FLAG_ALLOW_RENDER_TARGET,
+                        ..Default::default()
+                    },
+                    D3D12_RESOURCE_STATE_PIXEL_SHADER_RESOURCE,
+                    None,
+                    &mut texture,
+                )
+            }
+            .inspect_err(|error| once!(warn, %error, "Streamline: could not allocate the HUD-free output"))
+            .ok()?;
+            let texture = texture?;
+            let heap = D3D12_HEAP_PROPERTIES { Type: D3D12_HEAP_TYPE_DEFAULT, ..Default::default() };
+            crate::hostmem::committed(crate::hostmem::Pool::FrameGen, &heap, &texture);
+            self.output = Some((size, format, texture));
+            D3D12_RESOURCE_STATE_PIXEL_SHADER_RESOURCE
+        } else {
+            D3D12_RESOURCE_STATE_NON_PIXEL_SHADER_RESOURCE
+        };
+        let (_, _, texture) = self.output.as_ref()?;
+        // SAFETY: this slot's output has the state left by its previous
+        // submitted recording, or the initial state when just allocated.
+        unsafe {
+            list.ResourceBarrier(&[crate::host::transition(texture, state, D3D12_RESOURCE_STATE_RENDER_TARGET)]);
+        }
+        let recorded = self.composer.as_mut()?.record(host, list, texture, size, format, output_color_space, base, &[]);
+        // SAFETY: the compositor leaves the output in render-target state.
+        // Restore its state even when no draw was recorded; the caller still
+        // submits the main presentation list when the optional tag is absent.
+        unsafe {
+            list.ResourceBarrier(&[crate::host::transition(
+                texture, D3D12_RESOURCE_STATE_RENDER_TARGET, D3D12_RESOURCE_STATE_NON_PIXEL_SHADER_RESOURCE,
+            )]);
+        }
+        recorded.then(|| texture.clone())
+    }
+}
+
 /// Before the present of frame `frame` (its Reflex number) of a picture of
-/// `size` (the back buffer's): the frame's constants and tags, and frame
-/// generation switched as the layer's setting asks. Call only on a swap
-/// chain that is Streamline's ([`live`]).
-pub(crate) fn before_present(frame: u64, size: [u32; 2]) {
+/// `size` (the back buffer's): the frame's constants and tags (depth, motion
+/// vectors, and optional HUD-free / UI buffers), and frame generation switched
+/// as the layer's setting asks. Call only on a swap chain that is Streamline's
+/// ([`live`]).
+pub(crate) fn before_present(
+    frame: u64,
+    size: [u32; 2],
+    hudless: Option<(ID3D12Resource, u32)>,
+    ui_color: Option<(ID3D12Resource, u32)>,
+) {
     if !live() {
         return;
     }
@@ -753,63 +840,87 @@ pub(crate) fn before_present(frame: u64, size: [u32; 2]) {
     }
     let Some(token) = frame_token(sl, index(frame)) else {
         once!(warn, frame, "Streamline: no frame token");
+        switch(functions, state, false, wanted, size);
         return;
     };
     let viewport = abi::ViewportHandle::new(VIEWPORT_FG);
     let active = wanted != 0 && crate::dlss::on() && crate::dlssfg::asks_dlss();
     let inputs = if active { crate::dlssfg::for_streamline() } else { None };
-    let tagged = match &inputs {
-        Some(f) => {
-            let constants = f.constants();
-            // SAFETY: constants for this frame and viewport.
-            let code = unsafe { (sl.set_constants)(&constants, token, &viewport) };
-            if code != 0 {
-                once!(warn, "Streamline: slSetConstants: {} ({code})", abi::result_name(code));
-            }
-            let mut depth = abi::Resource::texture(f.depth.as_raw(), INPUT_STATE);
-            let mut vectors = abi::Resource::texture(f.vectors.as_raw(), INPUT_STATE);
-            let tags = [
-                abi::ResourceTag::new(&mut depth, abi::BUFFER_DEPTH, abi::VALID_UNTIL_PRESENT, abi::Extent::sized(f.render)),
-                abi::ResourceTag::new(&mut vectors, abi::BUFFER_MOTION_VECTORS, abi::VALID_UNTIL_PRESENT, abi::Extent::sized(f.vectors_size)),
-            ];
-            // SAFETY: tags of live textures of ours in their state of rest;
-            // the lists that wrote them were submitted before this present.
-            let code = unsafe { (sl.set_tag_for_frame)(token, &viewport, tags.as_ptr(), tags.len() as u32, std::ptr::null_mut()) };
-            if code != 0 {
-                once!(warn, "Streamline: slSetTagForFrame: {} ({code})", abi::result_name(code));
-            }
-            once!(
-                info,
-                render = ?f.render,
-                motion_vectors = ?f.vectors_size,
-                back_buffer = ?size,
-                camera = f.camera,
-                near = constants.camera_near,
-                far = constants.camera_far,
-                fov = constants.camera_fov,
-                depth_inverted = constants.depth_inverted,
-                jitter = ?constants.jitter_offset,
-                mvec_scale = ?constants.mvec_scale,
-                "Streamline: the first frame with depth and motion vectors tagged"
-            );
-            code == 0
+    let has_hudless = hudless.is_some();
+    let has_ui = ui_color.is_some();
+    let tagged = inputs.as_ref().is_some_and(|f| {
+        let constants = f.constants();
+        // SAFETY: constants for this frame and viewport.
+        let code = unsafe { (sl.set_constants)(&constants, token, &viewport) };
+        if code != 0 {
+            once!(warn, "Streamline: slSetConstants: {} ({code})", abi::result_name(code));
+            return false;
         }
-        None => {
-            if state.on {
-                // No upscaling this frame (a menu, a load): what was tagged
-                // may no longer hold what it did.
-                let tags = [abi::BUFFER_DEPTH, abi::BUFFER_MOTION_VECTORS]
-                    .map(|kind| abi::ResourceTag::new(std::ptr::null_mut(), kind, abi::VALID_UNTIL_PRESENT, abi::Extent::sized(size)));
-                // SAFETY: null tags.
-                unsafe { (sl.set_tag_for_frame)(token, &viewport, tags.as_ptr(), tags.len() as u32, std::ptr::null_mut()) };
-            }
-            false
+        let mut resources = vec![
+            (abi::Resource::texture(f.depth.as_raw(), INPUT_STATE), abi::BUFFER_DEPTH, f.render),
+            (
+                abi::Resource::texture(f.vectors.as_raw(), INPUT_STATE),
+                abi::BUFFER_MOTION_VECTORS,
+                f.vectors_size,
+            ),
+        ];
+        if let Some((ref h, h_state)) = hudless {
+            resources.push((abi::Resource::texture(h.as_raw(), h_state), abi::BUFFER_HUDLESS_COLOR, size));
         }
-    };
+        if let Some((ref u, u_state)) = ui_color {
+            resources.push((
+                abi::Resource::texture(u.as_raw(), u_state),
+                abi::BUFFER_UI_COLOR_AND_ALPHA,
+                size,
+            ));
+        }
+        let tags: Vec<abi::ResourceTag> = resources
+            .iter_mut()
+            .map(|(r, kind, ext)| {
+                abi::ResourceTag::new(r, *kind, abi::VALID_UNTIL_PRESENT, abi::Extent::sized(*ext))
+            })
+            .collect();
+        // SAFETY: tags of live textures of ours in their state of rest;
+        // the lists that wrote them were submitted before this present.
+        let code = unsafe { (sl.set_tag_for_frame)(token, &viewport, tags.as_ptr(), tags.len() as u32, std::ptr::null_mut()) };
+        if code != 0 {
+            once!(warn, "Streamline: slSetTagForFrame: {} ({code})", abi::result_name(code));
+            return false;
+        }
+        once!(
+            info,
+            render = ?f.render,
+            motion_vectors = ?f.vectors_size,
+            back_buffer = ?size,
+            camera = f.camera,
+            hudless = has_hudless,
+            ui_color = has_ui,
+            near = constants.camera_near,
+            far = constants.camera_far,
+            fov = constants.camera_fov,
+            depth_inverted = constants.depth_inverted,
+            jitter = ?constants.jitter_offset,
+            mvec_scale = ?constants.mvec_scale,
+            "Streamline: the first frame with depth, motion vectors, and UI exclusion tagged"
+        );
+        true
+    });
+    if !tagged && state.on {
+        // A menu, load or rejected input invalidates the previous tags.
+        let tags = [
+            abi::BUFFER_DEPTH,
+            abi::BUFFER_MOTION_VECTORS,
+            abi::BUFFER_HUDLESS_COLOR,
+            abi::BUFFER_UI_COLOR_AND_ALPHA,
+        ]
+        .map(|kind| abi::ResourceTag::new(std::ptr::null_mut(), kind, abi::VALID_UNTIL_PRESENT, abi::Extent::sized(size)));
+        // SAFETY: null tags.
+        unsafe { (sl.set_tag_for_frame)(token, &viewport, tags.as_ptr(), tags.len() as u32, std::ptr::null_mut()) };
+    }
     if tagged { &TAGGED } else { &UNTAGGED }.fetch_add(1, Relaxed);
     if let Some(f) = inputs {
-        state.kept.push(f.keep);
-        if state.kept.len() > 4 {
+        state.kept.push(Box::new((f.keep, hudless, ui_color)));
+        while state.kept.len() > 4 {
             state.kept.remove(0);
         }
     }
'@
            Reason = 'Preserve #1558 Streamline input gating while adding HDR-aware UI and HUDless tags.'
        }
        1416 = @{
            Index = @'
100644 d1453af38c0034efdc53dff0643a66a6efdcfbc1 1	crates/larp-gpu/src/dlss.rs
100644 f3acdbc1a36d90209efd32d2deb78b189f450150 2	crates/larp-gpu/src/dlss.rs
100644 6fee1dbd37bb04326967a286c62d1f810b52e660 3	crates/larp-gpu/src/dlss.rs
'@
            Patch = @'
diff --git a/crates/larp-gpu/src/dlss.rs b/crates/larp-gpu/src/dlss.rs
index f3acdbc..07cf0bb 100644
--- a/crates/larp-gpu/src/dlss.rs
+++ b/crates/larp-gpu/src/dlss.rs
@@ -1803,17 +1803,20 @@ pub extern "system" fn dispatch(context: *mut *mut c_void, desc: *const u8) -> u
                 map.set_resource(c"Depth", depth);
                 map.set_resource(c"MotionVectors", vectors);
                 map.set_resource(c"ExposureTexture", exposure.unwrap_or(std::ptr::null_mut()));
-                map.set_f32(c"Jitter.Offset.X", jitter[0]);
-                map.set_f32(c"Jitter.Offset.Y", jitter[1]);
-                map.set_f32(c"MV.Scale.X", if scale[0] == 0.0 { 1.0 } else { scale[0] });
-                map.set_f32(c"MV.Scale.Y", if scale[1] == 0.0 { 1.0 } else { scale[1] });
+                let safe_jitter = sanitize_jitter(jitter);
+                let safe_scale = sanitize_mv_scale(scale);
+                let (safe_pre_exposure, safe_frame_ms) = sanitize_scalars(pre_exposure, frame_ms);
+                map.set_f32(c"Jitter.Offset.X", safe_jitter[0]);
+                map.set_f32(c"Jitter.Offset.Y", safe_jitter[1]);
+                map.set_f32(c"MV.Scale.X", safe_scale[0]);
+                map.set_f32(c"MV.Scale.Y", safe_scale[1]);
                 map.set_i32(c"Reset", i32::from(reset));
                 map.set_f32(c"Sharpness", 0.0);
                 map.set_u32(c"DLSS.Render.Subrect.Dimensions.Width", render[0]);
                 map.set_u32(c"DLSS.Render.Subrect.Dimensions.Height", render[1]);
-                map.set_f32(c"DLSS.Pre.Exposure", if pre_exposure == 0.0 { 1.0 } else { pre_exposure });
+                map.set_f32(c"DLSS.Pre.Exposure", safe_pre_exposure);
                 map.set_f32(c"DLSS.Exposure.Scale", 1.0);
-                map.set_f32(c"FrameTimeDeltaInMsec", frame_ms);
+                map.set_f32(c"FrameTimeDeltaInMsec", safe_frame_ms);
                 // SAFETY: an open host list, a live feature and its map.
                 let result = unsafe { (ngx.evaluate)(raw, feature.handle as *const c_void, map.params, std::ptr::null()) };
                 feature.history.evaluated(dispatch, result);
@@ -1871,6 +1874,7 @@ pub extern "system" fn dispatch(context: *mut *mut c_void, desc: *const u8) -> u
 mod tests {
     use super::{
         FFX_LEGACY_STATE_MAP, FfxLegacyState, History, ffx_legacy_state, plan_reactive_transition,
+        sanitize_jitter, sanitize_mv_scale, sanitize_scalars,
         with_reactive_transition,
     };
 
@@ -2007,6 +2011,52 @@ mod tests {
             None
         );
     }
+
+    #[test]
+    fn sanitizes_nonfinite_and_out_of_range_dlss_scalars() {
+        assert_eq!(sanitize_jitter([0.25, -0.5]), [0.25, -0.5]);
+        assert_eq!(sanitize_jitter([f32::NAN, f32::INFINITY]), [0.0, 0.0]);
+        assert_eq!(sanitize_jitter([f32::NEG_INFINITY, 0.125]), [0.0, 0.125]);
+
+        assert_eq!(sanitize_mv_scale([1.0, 2.0]), [1.0, 2.0]);
+        assert_eq!(sanitize_mv_scale([-1.0, -0.5]), [-1.0, -0.5]);
+        assert_eq!(sanitize_mv_scale([0.0, -0.0]), [1.0, 1.0]);
+        assert_eq!(sanitize_mv_scale([f32::NAN, f32::INFINITY]), [1.0, 1.0]);
+        assert_eq!(sanitize_mv_scale([f32::NEG_INFINITY, -0.25]), [1.0, -0.25]);
+
+        assert_eq!(sanitize_scalars(2.5, 8.3), (2.5, 8.3));
+        assert_eq!(sanitize_scalars(1.0, 0.0), (1.0, 0.0));
+        assert_eq!(sanitize_scalars(0.0, -1.0), (1.0, 16.667));
+        assert_eq!(sanitize_scalars(-0.5, f32::NAN), (1.0, 16.667));
+        assert_eq!(sanitize_scalars(f32::NAN, f32::INFINITY), (1.0, 16.667));
+        assert_eq!(sanitize_scalars(f32::INFINITY, f32::NEG_INFINITY), (1.0, 16.667));
+    }
+}
+
+/// Replaces non-finite jitter offsets with `0.0` before passing to NGX.
+fn sanitize_jitter(jitter: [f32; 2]) -> [f32; 2] {
+    jitter.map(|v| if v.is_finite() { v } else { 0.0 })
+}
+
+/// Replaces zero (`±0.0`) or non-finite motion-vector scale components with `1.0`
+/// before passing to NGX, preserving valid negative scales.
+fn sanitize_mv_scale(scale: [f32; 2]) -> [f32; 2] {
+    scale.map(|v| if v.is_finite() && v != 0.0 { v } else { 1.0 })
+}
+
+/// Replaces non-positive/non-finite pre-exposure and negative/non-finite frame deltas.
+fn sanitize_scalars(pre_exposure: f32, frame_ms: f32) -> (f32, f32) {
+    let pre = if pre_exposure.is_finite() && pre_exposure > 0.0 {
+        pre_exposure
+    } else {
+        1.0
+    };
+    let delta = if frame_ms.is_finite() && frame_ms >= 0.0 {
+        frame_ms
+    } else {
+        16.667
+    };
+    (pre, delta)
 }
 
 /// The report's line (diagnostics builds): what was counted since the last.
'@
            Reason = 'Add the scalar guards inside the reactive-mask transition from #1558.'
        }
        1601 = @{
            Index = @'
100644 0bcb61c8f9144b1cb0e742ccd60133e00ee65deb 1	crates/larp-gpu/src/dlssfg.rs
100644 2312a5894f3361dd6e6ce65246327a8969a95ccd 2	crates/larp-gpu/src/dlssfg.rs
100644 15342145fcb7f11e834d9017b9e57ab3a8c53e9b 3	crates/larp-gpu/src/dlssfg.rs
100644 3bd9fda093f37c792e0f007bed466dc43d6208d3 1	crates/larp-gpu/src/fsrfg.rs
100644 2411dd2d35e4bf3521e776727f0f91a0c374cb39 2	crates/larp-gpu/src/fsrfg.rs
100644 d3d5bd97630cec0c6fc9049634d45bc7ab59bac1 3	crates/larp-gpu/src/fsrfg.rs
100644 ada3f1c02c673a4394db9c6f7f6702a21718db78 1	crates/larp-gpu/src/mvfg.hlsl
100644 a9077984e04e907aebb0d3f0caf1077a2125e006 2	crates/larp-gpu/src/mvfg.hlsl
100644 3047f817c5732c63e9ee4b96de66255663da36e9 3	crates/larp-gpu/src/mvfg.hlsl
100644 bbf71ffd419ebeef38d7f050218273d367951640 1	crates/larp-gpu/src/mvfg.rs
100644 8b51c1a1a5459aaf970892fb74d3a6be6b5e436f 2	crates/larp-gpu/src/mvfg.rs
100644 31e9197a32dd1d587331ea85faf273a3bba2a55b 3	crates/larp-gpu/src/mvfg.rs
100644 83b80c08f0c5f0b9a850a3a3072677b278e5c694 1	crates/larp-gpu/src/planes.rs
100644 2f144ce2cb565eb16633074f478003c4adae9e33 2	crates/larp-gpu/src/planes.rs
100644 85255bb1dd8075ef19031d6aa55835d6a16271c2 3	crates/larp-gpu/src/planes.rs
'@
            Patch = @'
diff --git a/crates/larp-gpu/src/mvfg.hlsl b/crates/larp-gpu/src/mvfg.hlsl
index a907798..dfff76d 100644
--- a/crates/larp-gpu/src/mvfg.hlsl
+++ b/crates/larp-gpu/src/mvfg.hlsl
@@ -253,7 +253,7 @@ float4 out_of(float3 c, float a)
 {
     if ((flags & F_HDR) != 0u)
         return float4(pq_decode(c / 255.0), a);
-    return float4(saturate(c / 255.0), a / 255.0);
+    return float4(saturate(c / 255.0), saturate(a / 255.0));
 }
 // is a texel next to this one clearly nearer than zP? (a background sample taken right beside something nearer
 // carries its color: soft edges)
'@
            Reason = 'Keep #1142 color-space transport and linear compositing, and take the MVFG output alpha clamp.'
        }
    }
    # PR 1959: retain the PR 1983 retirement buckets and use the async-safe target.
    if ($PrNumber -eq 1959) {
        $expected1959 = @'
100644 a3a08b04c159d942d056fff8aaf416fbb79b9783 1	crates/larp-gpu/src/host.rs
100644 d29420c9a1fac485956bf895922f23024ea30dc7 2	crates/larp-gpu/src/host.rs
100644 be29e9fc03a49451a2aa9660efc52094a9c588a9 3	crates/larp-gpu/src/host.rs
'@
        $actual1959 = @(Invoke-Checked git @('ls-files', '--unmerged')) -join "`n"
        if ($actual1959 -cne ($expected1959 -replace "`r`n", "`n")) { return $false }
        $path1959 = 'crates/larp-gpu/src/host.rs'
        $full1959 = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($path1959)
        $raw1959 = [IO.File]::ReadAllText($full1959)
        $fixed1959 = $raw1959.Replace("`r`n", "`n")
        $pattern1959 = '(?ms)^<<<<<<<[^\n]*\n(.*?)^=======[^\n]*\n(.*?)^>>>>>>>[^\n]*(?:\n|$)'
        $blocks1959 = [regex]::Matches($fixed1959, $pattern1959)
        if ($blocks1959.Count -ne 2) { throw 'Unexpected PR 1959 conflict count' }
        for ($i1959 = $blocks1959.Count - 1; $i1959 -ge 0; $i1959--) {
            $m1959 = $blocks1959[$i1959]
            $ours1959 = $m1959.Groups[1].Value
            $theirs1959 = $m1959.Groups[2].Value
            if ($i1959 -eq 0) {
                if (-not ($ours1959.Contains('.entry(started)') -and $ours1959.Contains('.push(Retired(Box::new(object)));') -and $theirs1959.Contains('.push((target, Retired(Box::new(object))));'))) { throw 'Unexpected PR 1959 retire conflict' }
            } else {
                if (-not ($ours1959.Contains('.entry(started)') -and $ours1959.Contains('.push((bytes, Box::new(object)));') -and $theirs1959.Contains('.push((target, bytes, Box::new(object)));'))) { throw 'Unexpected PR 1959 retire_release conflict' }
            }
            $replacement1959 = $ours1959.Replace('.entry(started)', '.entry(target)')
            $fixed1959 = $fixed1959.Remove($m1959.Index, $m1959.Length).Insert($m1959.Index, $replacement1959)
        }
        if ($fixed1959 -match '(?m)^<<<<<<<|^=======|^>>>>>>>') { throw 'Conflict markers remain in PR 1959' }
        if ($raw1959.Contains("`r`n")) { $fixed1959 = $fixed1959.Replace("`n", "`r`n") }
        [IO.File]::WriteAllText($full1959, $fixed1959, [Text.UTF8Encoding]::new($false))
        Invoke-Checked git @('add', '--', $path1959) | Out-Host
        if (@(Invoke-Checked git @('ls-files', '-u')).Count -gt 0) { throw 'Unmerged PR 1959 entries remain' }
        Invoke-Checked git @('diff', '--cached', '--check') | Out-Host
        Write-Host 'Resolved PR #1959: preserve retirement buckets and use async-safe submission targets.'
        return $true
    }

    # PR 1983: keep the existing atomic descriptor return and budgeted writer.
    if ($PrNumber -eq 1983) {
        $expected1983 = @'
100644 ff53cb9e549df159998ee8dc3caf460c15e8fd37 1	crates/larp-gpu/src/descriptor/host.rs
100644 0ce8bc525319ff49506f42e38f4c53767873e731 2	crates/larp-gpu/src/descriptor/host.rs
100644 5407734685f1d4f14d62bdd8f9a12e21e8af6622 3	crates/larp-gpu/src/descriptor/host.rs
100644 c755eeef1bd22df85c36524c702987e35f5c949b 1	crates/larp-gpu/src/lib.rs
100644 f2c9ec9e33902e9ac5c2145d52a3c649c707b69f 2	crates/larp-gpu/src/lib.rs
100644 777b3aec092232fe27163ac1d09d313e1e0efb97 3	crates/larp-gpu/src/lib.rs
100644 5d0faa6469d5ee8e74c50b0c6f38ea2a563e9cbc 1	crates/larp-gpu/src/pipeline/blobs.rs
100644 37c6b0c4b06a6c58780366202a7d38db268ee58a 2	crates/larp-gpu/src/pipeline/blobs.rs
100644 e57dda7a335562eb8c3ab7168867ec39d2207283 3	crates/larp-gpu/src/pipeline/blobs.rs
'@
        $actual1983 = @(Invoke-Checked git @('ls-files', '--unmerged')) -join "`n"
        if ($actual1983 -cne ($expected1983 -replace "`r`n", "`n")) { return $false }
        $pattern1983 = '(?ms)^<<<<<<<[^\n]*\n(.*?)^=======[^\n]*\n(.*?)^>>>>>>>[^\n]*(?:\n|$)'
        $paths1983 = @('crates/larp-gpu/src/descriptor/host.rs', 'crates/larp-gpu/src/lib.rs', 'crates/larp-gpu/src/pipeline/blobs.rs')
        foreach ($path1983 in $paths1983) {
            $full1983 = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($path1983)
            $raw1983 = [IO.File]::ReadAllText($full1983)
            $lf1983 = $raw1983.Replace("`r`n", "`n")
            $blocks1983 = [regex]::Matches($lf1983, $pattern1983)
            if ($blocks1983.Count -ne 1) { throw "Unexpected PR 1983 conflict count in $path1983" }
            $m1983 = $blocks1983[0]
            $ours1983 = $m1983.Groups[1].Value
            $theirs1983 = $m1983.Groups[2].Value
            if ($path1983.EndsWith('/descriptor/host.rs')) {
                if (-not ($ours1983.Contains('crate::host::retire(old);') -and $theirs1983.Contains('self.dynamic_kept.load'))) { throw 'Unexpected PR 1983 descriptor conflict' }
                # Keep release and resource removal under the same allocation lock.
                # Do not introduce the incoming unlocked retirement pass.
                $replacement1983 = $ours1983
            } elseif ($path1983.EndsWith('/lib.rs')) {
                if (-not ($ours1983.Contains('on_alt_enter') -and $theirs1983.Contains('on_background_thread'))) { throw 'Unexpected PR 1983 export conflict' }
                $replacement1983 = $ours1983.Replace('on_alt_enter,', 'on_alt_enter, on_background_thread,')
            } else {
                if (-not ($ours1983.Contains('writer().is_some_and') -and $theirs1983.Contains('crate::host::background_thread();'))) { throw 'Unexpected PR 1983 writer conflict' }
                $replacement1983 = $ours1983
            }
            $fixed1983 = $lf1983.Remove($m1983.Index, $m1983.Length).Insert($m1983.Index, $replacement1983)
            if ($path1983.EndsWith('/pipeline/blobs.rs')) {
                $writerStart1983 = $fixed1983.IndexOf('fn writer()')
                $sendStart1983 = $fixed1983.IndexOf('fn send(job: Job)', $writerStart1983)
                if ($writerStart1983 -lt 0 -or $sendStart1983 -le $writerStart1983) { throw 'Unexpected PR 1983 writer layout' }
                $writer1983 = $fixed1983.Substring($writerStart1983, $sendStart1983 - $writerStart1983)
                if (-not $writer1983.Contains('crate::host::background_thread();')) {
                    $spawn1983 = [regex]::Matches($writer1983, '(?m)\.spawn\(move \|\| \{[^\S\n]*\n([ \t]*)')
                    if ($spawn1983.Count -ne 1) { throw 'Unexpected PR 1983 writer spawn' }
                    $s1983 = $spawn1983[0]
                    $indent1983 = $s1983.Groups[1].Value
                    $fixed1983 = $fixed1983.Insert($writerStart1983 + $s1983.Index + $s1983.Length, "crate::host::background_thread();`n$indent1983")
                }
            }
            if ($fixed1983 -match '(?m)^<<<<<<<|^=======|^>>>>>>>') { throw 'Conflict markers remain in PR 1983' }
            if ($raw1983.Contains("`r`n")) { $fixed1983 = $fixed1983.Replace("`n", "`r`n") }
            [IO.File]::WriteAllText($full1983, $fixed1983, [Text.UTF8Encoding]::new($false))
            Invoke-Checked git @('add', '--', $path1983) | Out-Host
        }
        if (@(Invoke-Checked git @('ls-files', '-u')).Count -gt 0) { throw 'Unmerged PR 1983 entries remain' }
        Invoke-Checked git @('diff', '--cached', '--check') | Out-Host
        Write-Host 'Resolved PR #1983: preserve locked descriptor retirement, both host exports and budgeted background writer.'
        return $true
    }

    # Latest PR 1552: resolve only the reviewed index stages, preserving both sides' telemetry.
    if ($PrNumber -eq 1552) {
        $expected1552 = @'
100644 38a879db7d86f45ad6c617c3799bd04fc64f4555 1	crates/larp-gpu/src/pipeline.rs
100644 31e7297b6bd467632b5575c145856e1bb9724642 2	crates/larp-gpu/src/pipeline.rs
100644 f2f89cca1402fa6c3db5c5a6367140f363721dd2 3	crates/larp-gpu/src/pipeline.rs
100644 e3c41539638be6fff1b3b93eea8964aed24456a9 1	crates/larp-gpu/src/pipeline/make.rs
100644 e4b3da497afafd1f7ee885c48ae6dfb547dd647d 2	crates/larp-gpu/src/pipeline/make.rs
100644 fdd1201b36dc563f75c080ff9d266cfe63bbfdb9 3	crates/larp-gpu/src/pipeline/make.rs
'@
        $actual1552 = @(Invoke-Checked git @('ls-files', '--unmerged')) -join "`n"
        if ($actual1552 -ceq ($expected1552 -replace "`r`n", "`n")) {
            $pattern1552 = '(?ms)^<<<<<<<[^\n]*\n(.*?)^=======[^\n]*\n(.*?)^>>>>>>>[^\n]*(?:\n|$)'
            $paths1552 = @('crates/larp-gpu/src/pipeline.rs', 'crates/larp-gpu/src/pipeline/make.rs')
            foreach ($path1552 in $paths1552) {
                $full1552 = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($path1552)
                $raw1552 = [IO.File]::ReadAllText($full1552)
                $lf1552 = $raw1552.Replace("`r`n", "`n")
                $blocks1552 = [regex]::Matches($lf1552, $pattern1552)
                $expectedCount1552 = if ($path1552.EndsWith('/make.rs')) { 5 } else { 1 }
                if ($blocks1552.Count -ne $expectedCount1552) { throw "Unexpected PR 1552 conflict count in $path1552" }
                $fixed1552 = [regex]::Replace($lf1552, $pattern1552, [System.Text.RegularExpressions.MatchEvaluator]{
                    param($m)
                    $ours = $m.Groups[1].Value
                    $theirs = $m.Groups[2].Value
                    if ($ours.Contains('pub(crate) mod pack;') -and $theirs.Contains('pub(crate) use make::SinceReport;')) {
                        return $ours + $theirs
                    }
                    if ($ours.Contains('fn blocked_ms()') -and $theirs.Contains('struct SinceReport')) {
                        # The common closing brace after the conflict closes since_report.
                        return $ours + "}`n`n" + $theirs
                    }
                    if ($ours.Contains('BLOCKED_US.fetch_add(waited.as_micros()') -and $theirs.Contains('waits().end(waited.as_micros()')) {
                        return $ours + $theirs
                    }
                    if ($ours.Contains('super::blobs::in_play(|| p.make());') -and $theirs.Contains('waits().making(true);')) {
                        return "    waits().making(true);`n" + $ours + "    waits().making(false);`n"
                    }
                    if ($ours.Contains('let whole = started.elapsed();') -and $theirs.Contains('waits().end(started.elapsed().as_micros()')) {
                        return $ours.Replace('    let waited = whole.min(left);', "    waits().end(whole.as_micros() as u64);`n    let waited = whole.min(left);")
                    }
                    throw 'Unexpected PR 1552 conflict content'
                })
                if ($fixed1552 -match '(?m)^<<<<<<<|^=======|^>>>>>>>') { throw 'Conflict markers remain in PR 1552' }
                if ($raw1552.Contains("`r`n")) { $fixed1552 = $fixed1552.Replace("`n", "`r`n") }
                [IO.File]::WriteAllText($full1552, $fixed1552, [Text.UTF8Encoding]::new($false))
                Invoke-Checked git @('add', '--', $path1552) | Out-Host
            }
            Invoke-Checked git @('diff', '--cached', '--check') | Out-Host
            Write-Host 'Resolved PR #1552: preserve shader pack, samplers, blocked time, in-play split and expanded wait telemetry.'
            return $true
        }
    }

    # PR 1108 and upstream sampler cache both add a module at the same anchor.
    # Resolve only a declaration-only conflict; leave every other conflict untouched.
    if ($PrNumber -eq 1108) {
        $paths1108 = @(Invoke-Checked git @('diff', '--name-only', '--diff-filter=U'))
        if ($paths1108.Count -eq 1 -and $paths1108[0] -ceq 'crates/larp-gpu/src/pipeline.rs') {
            $path1108 = $paths1108[0]
            $raw1108 = [IO.File]::ReadAllText($ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($path1108))
            $lf1108 = $raw1108.Replace("`r`n", "`n")
            $pattern1108 = '(?m)^<<<<<<<[^\n]*\n(?:pub\(crate\) mod samplers;\n)=======[^\n]*\n(?:pub\(crate\) mod pack;\n)>>>>>>>[^\n]*(?=\n|$)'
            $matches1108 = [regex]::Matches($lf1108, $pattern1108)
            if ($matches1108.Count -eq 1 -and ([regex]::Matches($lf1108, '(?m)^<<<<<<< ').Count -eq 1)) {
                $fixed1108 = [regex]::Replace($lf1108, $pattern1108, "pub(crate) mod pack;`npub(crate) mod samplers;")
                if ($raw1108.Contains("`r`n")) { $fixed1108 = $fixed1108.Replace("`n", "`r`n") }
                [IO.File]::WriteAllText($ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($path1108), $fixed1108, [Text.UTF8Encoding]::new($false))
                Write-Host 'Resolving PR #1108: retain upstream samplers and incoming shader pack.'
                Invoke-Checked git @('add', '--', $path1108) | Out-Host
                return $true
            }
        }
    }

    $resolution = $resolutions[$PrNumber]
    if (-not $resolution) { return $false }

    $unmerged = @(Invoke-Checked git @('ls-files', '--unmerged'))
    $actualIndex = $unmerged -join "`n"
    $expectedIndex = $resolution.Index -replace "`r`n", "`n"
    # PR 1074: unrelated edits to the upstream environment-variable documentation
    # may change its stage-2 blob. Keep every other stage exact; the reviewed
    # patch must still apply with full context to the current documentation.
    if ($PrNumber -eq 1074) {
        $docStage = '(?m)^100644 [0-9a-f]{40} 2\tdocs/environment-variables\.md
        return $false
    }
    $paths = @($unmerged | ForEach-Object { ($_ -split "`t", 2)[1] } | Select-Object -Unique)
    Write-Host "Resolving PR #$PrNumber. $($resolution.Reason)"
    $side = '--ours'
    if ($resolution.UseIncoming) { $side = '--theirs' }
    Invoke-Checked git (@('checkout', $side, '--') + $paths) | Out-Host
    Invoke-Checked git (@('add', '--') + $paths) | Out-Host
    if (-not $resolution.Patch) { return $true }

    $patchFile = [System.IO.Path]::GetTempFileName()
    try {
        $patch = ($resolution.Patch -replace "`r`n", "`n") + "`n"
        [System.IO.File]::WriteAllText($patchFile, $patch, [System.Text.UTF8Encoding]::new($false))
        Invoke-Checked git @('apply', '--cached', '--whitespace=nowarn', $patchFile) | Out-Host
        Invoke-Checked git (@('restore', '--worktree', '--') + $paths) | Out-Host
    } finally {
        Remove-Item -LiteralPath $patchFile -ErrorAction SilentlyContinue
    }
    return $true
}

# Targeted ports of the two DILIH commits. Never replace the existing PR-modified files wholesale.
function Edit-LarpSource {
    param([string]$Path, [string]$Old, [string]$New)
    $full = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)
    $original = [IO.File]::ReadAllText($full)
    $lf = $original.Replace("`r`n", "`n")
    $oldLf = $Old.Replace("`r`n", "`n")
    $newLf = $New.Replace("`r`n", "`n")
    $at = $lf.IndexOf($oldLf, [StringComparison]::Ordinal)
    if ($at -lt 0 -or $at -ne $lf.LastIndexOf($oldLf, [StringComparison]::Ordinal)) {
        throw "Port anchor missing or ambiguous in $Path; refusing to overwrite unrelated changes. Anchor: $Old"
    }
    $lf = $lf.Substring(0, $at) + $newLf + $lf.Substring($at + $oldLf.Length)
    if ($original.Contains("`r`n")) { $lf = $lf.Replace("`n", "`r`n") }
    [IO.File]::WriteAllText($full, $lf, [Text.UTF8Encoding]::new($false))
    Invoke-Checked git @('add', '--', $Path) | Out-Host
}

function Add-LarpSource {
    param([string]$Path, [string]$Text)
    $full = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)
    $original = [IO.File]::ReadAllText($full)
    $lf = $original.Replace("`r`n", "`n").TrimEnd("`n") + "`n`n" + $Text.Replace("`r`n", "`n").TrimEnd("`n") + "`n"
    if ($original.Contains("`r`n")) { $lf = $lf.Replace("`n", "`r`n") }
    [IO.File]::WriteAllText($full, $lf, [Text.UTF8Encoding]::new($false))
    Invoke-Checked git @('add', '--', $Path) | Out-Host
}

function Apply-LarpTexturePort {
    param([string]$Commit)
    # Use the exact pinned fork diff for the texture implementation, its tests, the host drain,
    # and the new cullfirst module. Exclude the one hunk touching #1534's scratch-buffer code.
    $paths = @(
        'crates/larp-gpu/src/cullfirst.rs',
        'crates/larp-gpu/src/host.rs',
        'crates/larp-gpu/src/lib.rs',
        'crates/larp-gpu/src/texevents.rs',
        'crates/larp-gpu/src/texlevels.rs',
        'crates/larp-gpu/src/texture.rs'
    )
    $diff = (Invoke-Checked git (@('diff', '--no-ext-diff', '--no-color', '--full-index', '--binary', "${Commit}^", $Commit, '--') + $paths)) -join "`n"
    $diff += "`n"
    # Match a complete hunk, including its context. Keep all other hunks byte-for-byte.
    $pattern = '(?ms)^@@ [^\n]*\n(?:(?!^@@ |^diff --git )[^\n]*\n)*'
    $hunks = @([regex]::Matches($diff, $pattern) | Where-Object {
        $_.Value.Contains('fn with_runs<R>') -and $_.Value.Contains('let mut missing = 0;')
    })
    if ($hunks.Count -ne 1) { throw 'Unexpected texture patch layout; expected exactly one with_runs hunk.' }
    $diff = $diff.Remove($hunks[0].Index, $hunks[0].Length)
    $tmp = [IO.Path]::GetTempFileName()
    try {
        [IO.File]::WriteAllText($tmp, $diff, [Text.UTF8Encoding]::new($false))
        Invoke-Checked git @('apply', '--cached', '--check', '-C1', '--whitespace=nowarn', $tmp) | Out-Host
        Invoke-Checked git @('apply', '--cached', '-C1', '--whitespace=nowarn', $tmp) | Out-Host
        Invoke-Checked git (@('restore', '--worktree', '--') + $paths) | Out-Host
    } finally { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue }

    $tex = 'crates/larp-gpu/src/texevents.rs'
    # A separate comment hunk can already have been applied by git.
    # The operational edits are independent of prose; restrict them to with_runs.
    $texPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($tex)
    $texRaw = [IO.File]::ReadAllText($texPath)
    $texLf = $texRaw.Replace("`r`n", "`n")
    $runPattern = '(?ms)^fn with_runs<R>\([^\n]*\n.*?^\}'
    $runMatches = [regex]::Matches($texLf, $runPattern)
    if ($runMatches.Count -ne 1) { throw 'Expected exactly one with_runs function' }
    $run = $runMatches[0].Value
    $updated = $run
    $attribute = '        #[cfg_attr(not(feature = "diagnostics"), allow(unused_mut))]' + "`n"
    if ($updated.Contains($attribute)) { $updated = $updated.Replace($attribute, '') }
    $oldMissing = @'
                #[cfg(feature = "diagnostics")]
                {
                    missing += (len as u64).saturating_sub(crate::texture::mapped_bytes(from as *const u8, len));
                }
'@
    $newMissing = @'
                if cfg!(feature = "diagnostics") || filled_on() {
                    missing += (len as u64).saturating_sub(crate::texture::mapped_bytes(from as *const u8, len));
                }
'@
    $oldMissing = $oldMissing.Replace("`r`n", "`n")
    $newMissing = $newMissing.Replace("`r`n", "`n")
    if ($updated.Contains($oldMissing)) { $updated = $updated.Replace($oldMissing, $newMissing) }
    if (-not $updated.Contains($newMissing) -or -not $updated.Contains('let mut missing = 0;') -or
        -not $updated.Contains('shrink_read_scratch(&mut read)') -or -not $updated.Contains('MAX_RETAINED_READ')) {
        throw 'The filled-level read accounting or PR 1534 scratch-buffer invariant is missing'
    }
    if ($updated -cne $run) { Edit-LarpSource $tex $run $updated }
    # Use existing containers rather than add fields to every Shader constructor (#1108).
    $old = @'
    if hashes.is_empty() {
        return None;
    }
    shaders
'@
    $new = @'
    if hashes.is_empty() {
        return None;
    }
    if crate::cullfirst::on() && shaders.iter().any(|s| crate::cullfirst::of_container(s.stage, &s.container)) {
        return None;
    }
    shaders
'@
    Edit-LarpSource 'crates/larp-gpu/src/pipeline.rs' $old $new
    # Critical culling chains bypass the budget entirely. Keep all existing branches for other pipelines.
    $old = @'
        start(p, REQUESTED);
        match budgeted_wait(
'@
    $new = @'
        start(p, REQUESTED);
        if crate::cullfirst::on() && p.shaders.iter().any(|s| crate::cullfirst::of_container(s.stage, &s.container)) {
            wait_for(p, frame);
            return p.made.get()?.as_ref();
        }
        match budgeted_wait(
'@
    Edit-LarpSource 'crates/larp-gpu/src/pipeline/make.rs' $old $new
    # The PR #1534 retained-scratch cap must still be present after the port.
    $texText = [IO.File]::ReadAllText($ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($tex))
    foreach ($marker in @('MAX_RETAINED_READ', 'shrink_read_scratch(&mut read)', 'filled_watch()', 'q.remakes')) {
        if (-not $texText.Contains($marker)) { throw "Missing texture invariant: $marker" }
    }
}

function Apply-LarpPrecompilePort {
    $app = 'apps/larp/src/main.rs'
    Edit-LarpSource $app "mod pieces;`nmod run;" "mod pieces;`nmod precompile;`nmod run;"
    $old = @'
    /// Show the paths the environment gives (`LARP_GAME_DIR`,
'@
    $new = @'
    /// Compile the shaders and recorded pipelines into the game caches before play.
    Precompile {
        /// Files or folders containing shader containers; omit for recorded pipelines only.
        paths: Vec<PathBuf>,
        /// Only previously drawn graphics, their recorded quad variants, and compute pipelines.
        #[arg(long)]
        used_only: bool,
        /// Return immediately when the completion stamp matches.
        #[arg(long)]
        if_needed: bool,
        /// Number of workers (1-64).
        #[arg(long, value_parser = clap::value_parser!(u16).range(1..=64))]
        jobs: Option<u16>,
    },
    /// Show the paths the environment gives (`LARP_GAME_DIR`,
'@
    Edit-LarpSource $app $old $new
    Edit-LarpSource $app '        Command::Config => show_config(),' @'
        Command::Precompile { paths, used_only, if_needed, jobs } => {
            precompile::run(paths, used_only, if_needed, jobs.map(usize::from))
        }
        Command::Config => show_config(),
'@
    Edit-LarpSource 'apps/larp/src/run.rs' 'fn pipelines_dir(cfg: &larp_core::Config, settings: &Path)' 'pub(crate) fn pipelines_dir(cfg: &larp_core::Config, settings: &Path)'
    Edit-LarpSource 'crates/larp-gpu/src/pipeline.rs' 'mod make;' "mod make;`npub mod precompile;"
    Edit-LarpSource 'crates/larp-hle/src/modules/d3d12x.rs' 'pub use larp_gpu::shader_replace;' "pub use larp_gpu::shader_replace;`npub use larp_gpu::pipeline::precompile;"
    Edit-LarpSource 'crates/larp-gpu/src/pipeline/make.rs' 'fn left_out(shaders: &[Arc<Shader>])' 'pub(super) fn left_out(shaders: &[Arc<Shader>])'
    Add-LarpSource 'crates/larp-gpu/src/shader_cache.rs' @'
/// Translation cache identity for the offline precompiler.
pub(crate) fn key_hex() -> String {
    build().iter().map(|b| format!("{b:02x}")).collect()
}
'@
    # Offline workers synchronously persist their blobs, serialized at the file writer.
    # Do NOT weaken the gameplay writer's 64 MiB budget or its nonblocking behavior.
    $blobs = 'crates/larp-gpu/src/pipeline/blobs.rs'
    $old = @'
fn keep(store: &Store, name: &str, blob: Arc<[u8]>, replace: bool) {
    keep_with_sender(store, BudgetRef::Static(&WRITER_BUDGET), writer(), name, blob, replace);
}
'@
    $new = @'
fn keep(store: &Store, name: &str, blob: Arc<[u8]>, replace: bool) {
    if PRECOMPILE.load(Relaxed) {
        if let Some(dir) = &store.entries {
            let _guard = PRECOMPILE_WRITER.lock().unwrap_or_else(|e| e.into_inner());
            write(dir, name, &blob, replace);
            return;
        }
    }
    keep_with_sender(store, BudgetRef::Static(&WRITER_BUDGET), writer(), name, blob, replace);
}
'@
    Edit-LarpSource $blobs $old $new
    Add-LarpSource $blobs @'
static PRECOMPILE: std::sync::atomic::AtomicBool = std::sync::atomic::AtomicBool::new(false);
static PRECOMPILE_WRITER: Mutex<()> = Mutex::new(());

pub(super) fn precompile_mode(on: bool) { PRECOMPILE.store(on, Relaxed); }

pub(super) fn precompile_folder() -> Option<PathBuf> { store()?.entries.clone() }

pub(super) fn precompile_failures() -> u64 {
    COUNTS.write_failed.load(Relaxed) + COUNTS.blob_failed.load(Relaxed) + COUNTS.dropped.load(Relaxed)
}

pub(super) fn precompile_flush(limit: Duration) -> bool {
    let began = Instant::now();
    while COUNTS.queue.load(Relaxed) > 0 && began.elapsed() < limit {
        std::thread::sleep(Duration::from_millis(20));
    }
    COUNTS.queue.load(Relaxed) == 0
}
'@
    $modules = @{
        'apps/larp/src/precompile.rs' = 'larp-precompile-app.rs'
        'crates/larp-gpu/src/pipeline/precompile.rs' = 'larp-precompile-gpu.rs'
    }
    foreach ($path in $modules.Keys) {
        if (Test-Path -LiteralPath $path) { throw "Unexpected existing module: $path" }
        Copy-Item -LiteralPath (Join-Path $PSScriptRoot $modules[$path]) -Destination $path
        Invoke-Checked git @('add', '--', $path) | Out-Host
    }
}


function Invoke-InstalledPrecompile {
    param([string]$Exe, [string]$Root, [int]$Jobs)
    $help = @(& $Exe --help)
    if ($LASTEXITCODE -ne 0) { throw 'Could not inspect installed larp CLI.' }
    if (-not ($help -match '^\s+precompile\s')) {
        Write-Host 'Offline precompile command unavailable; skipping.'
        return
    }
    if (Get-Process -Name 'larp' -ErrorAction SilentlyContinue) {
        throw 'Close LARP before offline precompile.'
    }
    $gameFile = Join-Path $Root 'game-dir.txt'
    if (-not (Test-Path -LiteralPath $gameFile -PathType Leaf)) { throw "Missing $gameFile" }
    $titleDir = (Get-Content -LiteralPath $gameFile -Encoding UTF8 -TotalCount 1).Trim()
    if (-not (Test-Path -LiteralPath (Join-Path $titleDir 'game_scarlett_master.exe') -PathType Leaf)) {
        throw "Invalid game directory in $gameFile"
    }
    $archives = @(Get-ChildItem -LiteralPath $titleDir -Recurse -File -Filter 'shaders.rpf' -ErrorAction Stop)
    if ($archives.Count -eq 0) { Write-Warning 'No shaders.rpf found; precompiling recorded pipelines only.' }
    $saved = @{}
    foreach ($entry in Get-ChildItem env:LARP_*) { $saved[$entry.Name] = $entry.Value }
    Push-Location -LiteralPath $Root
    try {
        # Use the normal launcher cache/model paths without executing launch.ps1.
        Get-ChildItem env:LARP_* | ForEach-Object { Remove-Item "env:$($_.Name)" }
        $env:LARP_GAME_DIR = $titleDir
        $env:LARP_CACHE_DIR = Join-Path $Root 'cache'
        $env:LARP_DATA_DIR = Join-Path $Root 'data'
        $env:LARP_DLSS_PATH = Join-Path (Split-Path -Parent $Exe) 'dlss'
        $env:LARP_FSR_PATH = Join-Path (Split-Path -Parent $Exe) 'fsr'
        if ($saved.ContainsKey('LARP_PIPELINE_CACHE_DIR')) {
            $env:LARP_PIPELINE_CACHE_DIR = $saved['LARP_PIPELINE_CACHE_DIR']
        }
        $logDir = Join-Path $Root 'logs'
        New-Item -ItemType Directory -Force -Path $logDir | Out-Null
        $log = Join-Path $logDir 'precompile.log'
        $arguments = @('precompile', '--if-needed', '--jobs', "$Jobs")
        $arguments += @($archives | ForEach-Object { $_.FullName })
        Write-Host "Offline shader/pipeline precompile ($Jobs workers); log: $log"
        $previous = $ErrorActionPreference
        try {
            $ErrorActionPreference = 'Continue'
            & $Exe @arguments 2>&1 | ForEach-Object { "$_" } | Tee-Object -LiteralPath $log
            $code = $LASTEXITCODE
        } finally { $ErrorActionPreference = $previous }
        if ($code -ne 0) { throw "Offline precompile exited $code. See $log" }
        if (Select-String -LiteralPath $log -Pattern 'precompile: incomplete|precompile: no selected pipeline recipes' -Quiet) {
            Write-Warning "Offline precompile incomplete or catalog empty. See $log; rerun after gameplay creates recipes."
        } else { Write-Host 'Offline precompile finished. See summary for compiled/cached/failed counts.' }
    } finally {
        Get-ChildItem env:LARP_* | ForEach-Object { Remove-Item "env:$($_.Name)" }
        foreach ($name in $saved.Keys) { [Environment]::SetEnvironmentVariable($name, $saved[$name], 'Process') }
        Pop-Location
    }
}

function Assert-StrippedWindowsExe {
    param([string]$Path, [switch]$RemoveCodeView)

    $access = [System.IO.FileAccess]::Read
    if ($RemoveCodeView) { $access = [System.IO.FileAccess]::ReadWrite }
    $stream = [System.IO.File]::Open($Path, [System.IO.FileMode]::Open, $access, [System.IO.FileShare]::Read)
    $reader = [System.IO.BinaryReader]::new($stream)
    try {
        $file = $reader.BaseStream
        if ($reader.ReadUInt16() -ne 0x5A4D) { throw "Missing DOS header in $Path." }
        $file.Position = 0x3c
        $peOffset = $reader.ReadUInt32()
        $file.Position = $peOffset
        if ($reader.ReadUInt32() -ne 0x4550 -or $reader.ReadUInt16() -ne 0x8664) {
            throw "Expected a Windows x64 PE executable at $Path."
        }
        $sectionCount = $reader.ReadUInt16()
        $file.Position = $peOffset + 12
        if ($reader.ReadUInt32() -ne 0 -or $reader.ReadUInt32() -ne 0) {
            throw "The executable contains a COFF symbol table: $Path."
        }
        $optionalHeaderSize = $reader.ReadUInt16()
        $optionalHeader = $peOffset + 24
        $file.Position = $optionalHeader
        if ($optionalHeaderSize -lt 112 -or $reader.ReadUInt16() -ne 0x20b) {
            throw "Invalid PE32+ optional header in $Path."
        }

        $file.Position = $optionalHeader + 108
        if ($reader.ReadUInt32() -le 6) { return }
        if ($optionalHeaderSize -lt 168) { throw "Truncated PE debug directory entry in $Path." }
        $file.Position = $optionalHeader + 160
        $debugRva = $reader.ReadUInt32()
        $debugSize = $reader.ReadUInt32()
        if ($debugRva -eq 0 -and $debugSize -eq 0) { return }
        if ($debugRva -eq 0 -or $debugSize -eq 0 -or ($debugSize % 28) -ne 0) {
            throw "Invalid PE debug directory in $Path."
        }

        $sections = @(
            for ($i = 0; $i -lt $sectionCount; $i++) {
                $file.Position = $optionalHeader + $optionalHeaderSize + (40 * $i) + 12
                [pscustomobject]@{
                    Rva = [long]$reader.ReadUInt32()
                    Size = [long]$reader.ReadUInt32()
                    Offset = [long]$reader.ReadUInt32()
                }
            }
        )
        $debugSection = $sections | Where-Object {
            $debugRva -ge $_.Rva -and ($debugRva + [long]$debugSize) -le ($_.Rva + $_.Size)
        } | Select-Object -First 1
        if (-not $debugSection) { throw "Could not map the PE debug directory in $Path." }
        $debugOffset = $debugSection.Offset + ($debugRva - $debugSection.Rva)
        $debugEnd = $debugOffset + $debugSize
        if ($debugEnd -gt $file.Length) { throw "Truncated PE debug directory in $Path." }

        $codeViewRecords = @(
            for ($entry = $debugOffset; $entry -lt $debugEnd; $entry += 28) {
                $file.Position = $entry + 12
                $kind = $reader.ReadUInt32()
                # These entries are empty or carry linker metadata.
                if ($kind -in 0, 12, 13, 14, 16, 20) { continue }
                if ($kind -ne 2 -or -not $RemoveCodeView) {
                    throw "The executable contains PE debug data (type $kind): $Path."
                }

                $size = [long]$reader.ReadUInt32()
                $rva = [long]$reader.ReadUInt32()
                $offset = [long]$reader.ReadUInt32()
                $end = $offset + $size
                $section = $sections | Where-Object {
                    $offset -ge $_.Offset -and $end -le ($_.Offset + $_.Size) -and
                        $rva -eq ($_.Rva + $offset - $_.Offset)
                } | Select-Object -First 1
                if (-not $section -or $size -lt 16 -or $end -gt $file.Length -or
                    ($offset -lt $debugEnd -and $end -gt $debugOffset)) {
                    throw "Invalid CodeView record in $Path."
                }
                $file.Position = $offset
                $signature = $reader.ReadUInt32()
                # MSVC CodeView records store a PDB reference (RSDS or NB10).
                if ($signature -notin 0x53445352, 0x3031424e) {
                    throw "Unrecognized CodeView record in $Path."
                }
                [pscustomobject]@{ Entry = $entry; Offset = $offset; Size = $size }
            }
        )
        if ($codeViewRecords.Count -eq 0) { return }

        # The certificate table uses a file offset. Never rewrite a signed image.
        $file.Position = $optionalHeader + 144
        if ($reader.ReadUInt32() -ne 0 -or $reader.ReadUInt32() -ne 0) {
            throw "Cannot remove CodeView records from a signed executable: $Path."
        }
        $zeros = [byte[]]::new(4096)
        foreach ($record in $codeViewRecords) {
            $file.Position = $record.Entry
            $file.Write($zeros, 0, 28)
            $file.Position = $record.Offset
            for ($remaining = $record.Size; $remaining -gt 0; $remaining -= $length) {
                $length = [int][Math]::Min($remaining, $zeros.Length)
                $file.Write($zeros, 0, $length)
            }
        }
        # Clear the obsolete checksum. It is optional for this unsigned user-mode executable.
        $file.Position = $optionalHeader + 64
        $file.Write($zeros, 0, 4)
        Write-Host "Removed $($codeViewRecords.Count) residual CodeView PDB reference(s) from the release copy."
    } finally {
        $reader.Dispose()
    }
}

if ($PatchOnly -and ($BuildOnly -or $RunTests)) {
    throw '-PatchOnly cannot be combined with -BuildOnly or -RunTests.'
}
$rrPatchPath = Join-Path $PSScriptRoot 'RicerBoy-DropItLikeItsHot-commit-5e7292bb73a159731933d811bf557787719bd534.patch'
if (-not (Test-Path -LiteralPath $rrPatchPath -PathType Leaf)) {
    throw "Save RicerBoy-DropItLikeItsHot-commit-5e7292bb73a159731933d811bf557787719bd534.patch beside this updater. Expected it at $rrPatchPath."
}

foreach ($supportFile in @('larp-precompile-app.rs', 'larp-precompile-gpu.rs')) {
    if (-not (Test-Path -LiteralPath (Join-Path $PSScriptRoot $supportFile) -PathType Leaf)) {
        throw "Missing port module: $supportFile. Extract the complete updater package."
    }
}

$requiredCommands = @('git')
if (-not $PatchOnly) { $requiredCommands += 'cargo' }
foreach ($command in $requiredCommands) {
    if (-not (Get-Command -Name $command -CommandType Application -ErrorAction SilentlyContinue)) {
        throw "Cannot find $command. Run from Developer PowerShell for VS 2022 with Git and Rust available."
    }
}

if ([string]::IsNullOrWhiteSpace($GameRoot)) {
    $GameRoot = 'D:\Games\Grand Theft Auto VI\CNF-Larp'
}
if ([string]::IsNullOrWhiteSpace($SourceRoot)) {
    $SourceRoot = 'D:\work\larp-updater-source-custom\build'
}
if (-not (Test-Path -LiteralPath $GameRoot -PathType Container)) {
    throw "Cannot find the LARP folder '$GameRoot'. Pass the folder that contains bin with -GameRoot."
}
$GameRoot = (Get-Item -LiteralPath $GameRoot).FullName
Write-Host "LARP install: $GameRoot"
Write-Host "Source checkout: $SourceRoot"
$bin = Join-Path $GameRoot 'bin'
$installedExe = Join-Path $bin 'larp.exe'
$installedShaders = Join-Path $bin 'shader-replace'
if (-not (Test-Path -LiteralPath $installedExe -PathType Leaf) -or
    -not (Test-Path -LiteralPath $installedShaders -PathType Container)) {
    throw "Expected an existing LARP runtime with bin\larp.exe and bin\shader-replace under $GameRoot."
}

$SourceRoot = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($SourceRoot)
$lockPath = Join-Path $GameRoot '.larp-update.lock'
try {
    $lock = [System.IO.FileStream]::new(
        $lockPath, [System.IO.FileMode]::OpenOrCreate, [System.IO.FileAccess]::ReadWrite,
        [System.IO.FileShare]::None, 4096, [System.IO.FileOptions]::DeleteOnClose
    )
} catch {
    throw "Could not lock the updater for $GameRoot. Check for another update or a permissions problem. $($_.Exception.Message)"
}

try {
    if (-not (Test-Path -LiteralPath $SourceRoot)) {
        New-Item -ItemType Directory -Path (Split-Path -Parent $SourceRoot) -Force | Out-Null
        Invoke-Checked git @('clone', '--branch', 'main', '--single-branch', $repository, $SourceRoot)
    }
    if (-not (Test-Path -LiteralPath (Join-Path $SourceRoot '.git'))) {
        throw "The source path already exists and is not a Git checkout. Choose a fresh -SourceRoot."
    }

    Push-Location -LiteralPath $SourceRoot
    try {
        $origin = Invoke-Checked git @('remote', 'get-url', 'origin')
        if ($origin -notin @($repository, $legacyRepository)) {
            throw "Unexpected Git origin in $SourceRoot ($origin). Choose a fresh -SourceRoot."
        }
        if (Invoke-Checked git @('status', '--porcelain')) {
            throw "There are local changes in $SourceRoot. Use a clean checkout or a fresh -SourceRoot."
        }

        # Fetch main and every PR together so a failed fetch cannot mix generations.
        $refspecs = @("+refs/heads/main:${mainRef}")
        $refspecs += foreach ($prNumber in ($prNumbers + $performancePrs)) {
            $remoteRef = "refs/pull/$prNumber/head"
            "+${remoteRef}:refs/remotes/origin/pr/$prNumber"
        }
        Invoke-Checked git (@('fetch', '--atomic', $repository) + $refspecs)
        $dilihRefspecs = foreach ($dilihCommit in $dilihCommits) {
            "+${dilihCommit}:refs/larp-updater/dilih/$dilihCommit"
        }
        Invoke-Checked git (@('fetch', '--atomic', '--no-tags', $dilihRepository) + $dilihRefspecs)
        $fork205Ref = 'refs/larp-updater/dilih/pr/205'
        Invoke-Checked git @('fetch', '--no-tags', $dilihRepository, "+refs/pull/205/head:${fork205Ref}")
        $fork205Head = Invoke-Checked git @('rev-parse', $fork205Ref)
        Write-Host "DropItLikeItsHot PR #205 head: $fork205Head"
        $extraForkPrs = @{ 197 = 'f61a37457a3fa3777116da026d520c2f98a3f360'; 108 = 'd5c3a192b7ebe4310fbd692a92304dd2d1267daa' }
        foreach ($number in @(197, 108)) {
            $localRef = "refs/larp-updater/dilih/pr/$number"
            Invoke-Checked git @('fetch', '--no-tags', $dilihRepository, "+refs/pull/$number/head:${localRef}")
            $liveHead = Invoke-Checked git @('rev-parse', $localRef)
            Write-Host "DropItLikeItsHot PR #$number head: $liveHead"
            if ($liveHead -ne $extraForkPrs[$number]) {
                throw "Fork PR #$number changed to $liveHead; refresh its reviewed targeted port."
            }
        }
        $extraForkCommits = @('c1b903f36dedec2bd14ef5f8d8454bbbc4148a52', '96212805248c2b83531fc4c0b1dab54c24e73082')
        foreach ($extraCommit in $extraForkCommits) {
            Invoke-Checked git @('fetch', '--no-tags', $dilihRepository, "+${extraCommit}:refs/larp-updater/dilih/$extraCommit")
        }
        $mainCommit = Invoke-Checked git @('rev-parse', $mainRef)
        Invoke-Checked git @('switch', '--detach', $mainCommit)
        Write-Host "Main commit: $mainCommit"

        $gitIdentity = @(
            '-c', 'user.name=LARP Custom Updater',
            '-c', 'user.email=larp-custom@localhost',
            '-c', 'commit.gpgsign=false'
        )
        foreach ($prNumber in $prNumbers) {
            $prCommit = Invoke-Checked git @('rev-parse', "refs/remotes/origin/pr/$prNumber")
            Write-Host "Applying PR #$prNumber at $prCommit"
            $message = "Apply LARP PR #$prNumber"
            try {
                Invoke-Checked git ($gitIdentity + @('merge', '--no-edit', '--no-ff', '-m', $message, $prCommit))
            } catch {
                $mergeError = $_
                $mergeHead = Invoke-Checked git @('rev-parse', '--git-path', 'MERGE_HEAD')
                if (-not (Test-Path -LiteralPath $mergeHead)) { throw }
                try {
                    if (-not (Resolve-KnownPrMerge -PrNumber $prNumber)) { throw $mergeError }
                    Invoke-Checked git ($gitIdentity + @('commit', '-m', $message))
                } catch {
                    $resolutionError = $_
                    Write-Host "Unresolved PR #$prNumber; index stages and conflict diff follow:"
                    & git ls-files -u
                    & git diff --cc --no-ext-diff
                    Invoke-Checked git @('merge', '--abort')
                    throw "Could not apply PR #$prNumber to the custom stack. No build or install was attempted. $resolutionError"
                }
            }
        }

        Write-Host 'Checking the DropItLikeItsHot DLSS Ray Reconstruction patch.'
        $rrTempPatch = [IO.Path]::GetTempFileName()
        try {
            # Git for Windows may check out patch archives as CRLF. Git apply
            # expects LF patch records, irrespective of the checkout settings.
            $rrText = [IO.File]::ReadAllText($rrPatchPath).Replace("`r`n", "`n")
            [IO.File]::WriteAllText($rrTempPatch, $rrText, [Text.UTF8Encoding]::new($false))
            # The archived RR port includes full preimage blob IDs. Try an exact
            # application first, then a real three-way merge with the current PR stack.
            # Never accept a partial patch or overwrite a conflicting source file.
            & git apply --check --index -- $rrTempPatch
            if ($LASTEXITCODE -eq 0) {
                Invoke-Checked git @('apply', '--index', '--', $rrTempPatch)
            } else {
                Write-Host 'DLSS RR: exact context changed; attempting a three-way application.'
                Invoke-Checked git @('apply', '--3way', '--index', '--', $rrTempPatch)
            }
            if (@(Invoke-Checked git @('ls-files', '-u')).Count -ne 0) {
                throw 'Unresolved DLSS RR index entries remain.'
            }
            Invoke-Checked git @('diff', '--cached', '--check') | Out-Host
        } catch {
            $rrError = $_
            Write-Host 'Unresolved DLSS RR port; index stages and conflict diff follow:'
            & git ls-files -u
            & git diff --cc --no-ext-diff
            Invoke-Checked git @('reset', '--hard', 'HEAD') | Out-Host
            throw "The DLSS Ray Reconstruction patch did not apply to the merged PR stack. Build and install were skipped. $rrError"
        } finally {
            Remove-Item -LiteralPath $rrTempPatch -Force -ErrorAction SilentlyContinue
        }
        Invoke-Checked git ($gitIdentity + @(
            'commit', '-m', 'Port DropItLikeItsHot DLSS Ray Reconstruction',
            '-m', 'Source: RicerBoy/DropItLikeItsHot@5e7292bb73a159731933d811bf557787719bd534'
        ))

        $pickOptions = $gitIdentity + @('-c', 'core.editor=true', '-c', 'rerere.enabled=false')
        foreach ($dilihCommit in $dilihCommits) {
            if ($dilihCommit -in @('dae497b13d5ff054c4841e0941eb4e80e16d3aec', 'f0fcc23866c091b89c2273b7b5a88497009fa0bf')) {
                Write-Host "Porting DropItLikeItsHot $dilihCommit onto the current custom stack"
                try {
                    if ($dilihCommit.StartsWith('dae497b1')) {
                        Apply-LarpTexturePort -Commit $dilihCommit
                        $message = 'Port DILIH filled texture levels and culling waits'
                    } else {
                        Apply-LarpPrecompilePort
                        $message = 'Port DILIH offline pipeline precompile to current catalog and cache APIs'
                    }
                    Invoke-Checked git @('diff', '--cached', '--check') | Out-Host
                    Invoke-Checked git ($gitIdentity + @('commit', '-m', $message, '-m', "Adapted from RicerBoy/DropItLikeItsHot@$dilihCommit (GPL-3.0-or-later).")) | Out-Host
                } catch {
                    $portError = $_
                    Invoke-Checked git @('reset', '--hard', 'HEAD') | Out-Host
                    throw "Could not port $dilihCommit. No build or install was attempted. $portError"
                }
                continue
            }
            Write-Host "Cherry-picking DropItLikeItsHot $dilihCommit"
            try {
                Invoke-Checked git ($pickOptions + @('cherry-pick', '-x', $dilihCommit))
            } catch {
                $pickError = $_
                $pickHead = Invoke-Checked git @('rev-parse', '--git-path', 'CHERRY_PICK_HEAD')
                if (-not (Test-Path -LiteralPath $pickHead)) { throw }
                try {
                    $unmerged = @(Invoke-Checked git @('diff', '--name-only', '--diff-filter=U'))
                    $forkDocs = @('CHANGELOG.md', 'CREDITS.md', 'README.md')
                    if ($dilihCommit -eq $dilihHdrCommit -and
                        ($unmerged -join "`n") -ceq ($forkDocs -join "`n")) {
                        Write-Host 'Resolving the HDR cherry-pick. Keep the LARP README and the incoming HDR code.'
                        Invoke-Checked git @('rm', '--', 'CHANGELOG.md', 'CREDITS.md')
                        Invoke-Checked git @('restore', '--source=HEAD', '--staged', '--worktree', '--', 'README.md')
                    } else {
                        throw $pickError
                    }
                    if (@(Invoke-Checked git @('ls-files', '-u')).Count -gt 0) {
                        throw 'Unmerged index entries remain.'
                    }
                    Invoke-Checked git ($pickOptions + @('cherry-pick', '--continue'))
                } catch {
                    $resolutionError = $_
                    Write-Host "Unresolved cherry-pick $dilihCommit; index stages and conflict diff follow:"
                    & git ls-files -u
                    & git diff --cc --no-ext-diff
                    Invoke-Checked git ($pickOptions + @('cherry-pick', '--abort'))
                    throw "Could not apply DropItLikeItsHot $dilihCommit. No build or install was attempted. $resolutionError"
                }
            }
        }

        # Apply the selected fork PR's actual change, not its unrelated branch ancestry.
        # Current PR 205 is a single-commit change. Future revisions with another
        # history need review rather than accidentally importing a fork release.
        $reviewed205 = '36a3a3d6cdbd75a8f420b7a9dd77eba830eba32a'
        if ($fork205Head -ne $reviewed205) {
            throw "DropItLikeItsHot PR #205 has changed to $fork205Head; refresh its targeted port before building."
        }
        $patch205 = Join-Path $PSScriptRoot 'RicerBoy-DropItLikeItsHot-PR205.patch'
        $tmp205 = [IO.Path]::GetTempFileName()
        try {
            # Apply the three functional hunks; append the regression test at
            # file scope because upstream has additional overlay tests.
            $text205 = [IO.File]::ReadAllText($patch205).Replace("`r`n", "`n")
            $testPattern205 = '(?ms)^@@ [^\n]*\n(?:(?!^@@ |^diff --git )[^\n]*\n)*'
            $tests205 = @([regex]::Matches($text205, $testPattern205) | Where-Object { $_.Value.Contains('+mod hdr_encode_tests {') })
            if ($tests205.Count -ne 1) { throw 'Unexpected PR 205 test hunk' }
            $test205 = (($tests205[0].Value -split "`n") | Where-Object { $_.StartsWith('+') } | ForEach-Object { $_.Substring(1) }) -join "`n"
            $test205 = $test205.Replace('Picture { width, height, pixels }', 'Picture { width, height, pixels, rgba: None }')
            $code205 = $text205.Remove($tests205[0].Index, $tests205[0].Length)
            [IO.File]::WriteAllText($tmp205, $code205, [Text.UTF8Encoding]::new($false))
            Invoke-Checked git @('apply', '--cached', '--check', '-C1', '--whitespace=nowarn', $tmp205) | Out-Host
            Invoke-Checked git @('apply', '--cached', '-C1', '--whitespace=nowarn', $tmp205) | Out-Host
            Invoke-Checked git @('restore', '--worktree', '--', 'crates/larp-gpu/src/overlay.rs') | Out-Host
            Add-LarpSource 'crates/larp-gpu/src/overlay.rs' $test205
            Invoke-Checked git @('diff', '--cached', '--check') | Out-Host
            Invoke-Checked git ($gitIdentity + @('commit', '-m', 'Port DropItLikeItsHot PR #205 HDR overlay encoding cache', '-m', "Source: RicerBoy/DropItLikeItsHot@$fork205Head")) | Out-Host
        } catch {
            $error205 = $_
            Invoke-Checked git @('reset', '--hard', 'HEAD') | Out-Host
            throw "Could not port DropItLikeItsHot PR #205. No build or install attempted. $error205"
        } finally {
            Remove-Item -LiteralPath $tmp205 -Force -ErrorAction SilentlyContinue
        }

        . (Join-Path $PSScriptRoot 'Apply-SelectedForkPorts.ps1')
        Invoke-SelectedForkPorts -GitIdentity $gitIdentity -MigrationRoot $PSScriptRoot

        foreach ($prNumber in $performancePrs) {
            $prCommit = Invoke-Checked git @('rev-parse', "refs/remotes/origin/pr/$prNumber")
            Write-Host "Applying PR #$prNumber at $prCommit"
            $message = "Apply LARP PR #$prNumber"
            try {
                Invoke-Checked git ($gitIdentity + @('merge', '--no-edit', '--no-ff', '-m', $message, $prCommit))
            } catch {
                $mergeError = $_
                $mergeHead = Invoke-Checked git @('rev-parse', '--git-path', 'MERGE_HEAD')
                if (-not (Test-Path -LiteralPath $mergeHead)) { throw }
                try {
                    if (-not (Resolve-KnownPrMerge -PrNumber $prNumber)) { throw $mergeError }
                    Invoke-Checked git ($gitIdentity + @('commit', '-m', $message))
                } catch {
                    $resolutionError = $_
                    Write-Host "Unresolved PR #$prNumber; index stages and conflict diff follow:"
                    & git ls-files -u
                    & git diff --cc --no-ext-diff
                    Invoke-Checked git @('merge', '--abort')
                    throw "Could not apply PR #$prNumber to the custom stack. No build or install was attempted. $resolutionError"
                }
            }
        }

        $commit = Invoke-Checked git @('rev-parse', 'HEAD')
        $shortCommit = $commit.Substring(0, 7)
        if ($PatchOnly) {
            Write-Host "Verified and applied the custom PRs, DLSS RR patch, and DropItLikeItsHot fixes at $commit"
            Write-Host "Source checkout: $SourceRoot"
            return
        }
        Write-Host "Building custom revision: $commit"

        $targetDir = Join-Path $SourceRoot 'target'
        $builtShaders = Join-Path $targetDir 'shader-replace'
        # This is generated build output. Start fresh so removed upstream shaders cannot carry over.
        if (Test-Path -LiteralPath $builtShaders) {
            $shaderDir = Get-Item -LiteralPath $builtShaders -Force
            if ($shaderDir.Attributes -band [System.IO.FileAttributes]::ReparsePoint) {
                throw "Generated shader output is a link. Use a fresh -SourceRoot."
            }
            Remove-Item -LiteralPath $builtShaders -Recurse -Force
        }

        if ($RunTests) {
            Invoke-Checked cargo @('test', '--locked', '--workspace', '--target', $target, '--target-dir', $targetDir)
        }
        # Upstream release emits line tables. Override it for the deployed executable.
        Invoke-Checked cargo @(
            'rustc', '--locked', '--release', '--no-default-features',
            '--config', 'profile.release.opt-level=3',
            '--config', 'profile.release.debug=0',
            '--config', 'profile.release.debug-assertions=false',
            '--config', 'profile.release.strip=true',
            '-p', 'larp', '--bin', 'larp', '--target', $target, '--target-dir', $targetDir,
            '--', '-C', 'link-arg=/DEBUG:NONE'
        )

        $builtExe = Join-Path $targetDir "$target\release\larp.exe"
        if (-not (Test-Path -LiteralPath $builtExe -PathType Leaf) -or
            -not (Test-Path -LiteralPath $builtShaders -PathType Container)) {
            throw 'The build did not produce the expected executable and shader directory.'
        }
        $shaderCount = @(Get-ChildItem -LiteralPath $builtShaders -Recurse -File -Filter '*.dxil').Count
        if ($shaderCount -eq 0) {
            throw 'The build did not produce any replacement shaders.'
        }
        # Preserve Cargo's output. Some link configurations leave a CodeView PDB reference.
        $releaseCopyDir = Join-Path $targetDir 'larp-deploy'
        New-Item -ItemType Directory -Path $releaseCopyDir -Force | Out-Null
        $releaseCopy = Join-Path $releaseCopyDir 'larp.exe'
        Copy-Item -LiteralPath $builtExe -Destination $releaseCopy -Force
        Assert-StrippedWindowsExe -Path $releaseCopy -RemoveCodeView
        Assert-StrippedWindowsExe -Path $releaseCopy
        $builtExe = $releaseCopy
        Write-Host 'Verified Windows x64 executable without debug symbols.'
        $hash = (Get-FileHash -LiteralPath $builtExe -Algorithm SHA256).Hash
    } finally {
        Pop-Location
    }

    if ($BuildOnly) {
        Write-Host "Built executable: $builtExe"
        Write-Host "Generated shaders: $builtShaders"
        Write-Host "SHA-256 $hash"
        return
    }

    if (Get-Process -Name 'larp' -ErrorAction SilentlyContinue) {
        throw 'Close LARP before installing. The build succeeded and the live files were untouched.'
    }

    # Keep staging and backups on the same volume as the live runtime.
    $stamp = Get-Date -Format 'yyyyMMdd-HHmmss-fff'
    $backup = Join-Path $GameRoot "backups\$stamp-$shortCommit"
    $stage = Join-Path $backup 'pending'
    New-Item -ItemType Directory -Path $stage | Out-Null
    Copy-Item -LiteralPath $builtExe -Destination $stage
    Copy-Item -LiteralPath $builtShaders -Destination $stage -Recurse

    $stagedExe = Join-Path $stage 'larp.exe'
    $stagedShaders = Join-Path $stage 'shader-replace'
    if ((Get-FileHash -LiteralPath $stagedExe -Algorithm SHA256).Hash -ne $hash -or
        @(Get-ChildItem -LiteralPath $stagedShaders -Recurse -File -Filter '*.dxil').Count -ne $shaderCount) {
        throw 'The staged copy did not match the build outputs. The live files were untouched.'
    }

    if (Get-Process -Name 'larp' -ErrorAction SilentlyContinue) {
        throw 'LARP started while staging. Close it and rerun the updater.'
    }

    $savedExe = Join-Path $backup 'larp.exe'
    $savedShaders = Join-Path $backup 'shader-replace'
    try {
        Move-Item -LiteralPath $installedExe -Destination $savedExe
        Move-Item -LiteralPath $installedShaders -Destination $savedShaders
        Move-Item -LiteralPath $stagedShaders -Destination $installedShaders
        Move-Item -LiteralPath $stagedExe -Destination $installedExe
        if ((Get-FileHash -LiteralPath $installedExe -Algorithm SHA256).Hash -ne $hash) {
            throw 'The installed executable failed its SHA-256 check.'
        }
    } catch {
        $deployError = $_
        $restoreErrors = @()
        foreach ($item in @(
            @{ Saved = $savedExe; Live = $installedExe; Pending = $stagedExe }
            @{ Saved = $savedShaders; Live = $installedShaders; Pending = $stagedShaders }
        )) {
            try {
                if (Test-Path -LiteralPath $item.Saved) {
                    if (Test-Path -LiteralPath $item.Live) {
                        Move-Item -LiteralPath $item.Live -Destination $item.Pending
                    }
                    Move-Item -LiteralPath $item.Saved -Destination $item.Live
                }
            } catch {
                $restoreErrors += $_.Exception.Message
            }
        }
        if ($restoreErrors.Count) {
            throw "Install failed: $deployError Automatic rollback was incomplete. Recover from $backup. $($restoreErrors -join ' | ')"
        }
        throw "Install failed and the previous installation was restored. $deployError"
    }

    Remove-Item -LiteralPath $stage -ErrorAction SilentlyContinue
    Write-Host "Installed $shortCommit to $bin"
    Write-Host "SHA-256 $hash"
    Write-Host "Rollback copy: $backup"
    if (-not $SkipPrecompile) {
        try { Invoke-InstalledPrecompile -Exe $installedExe -Root $GameRoot -Jobs $PrecompileJobs }
        catch { Write-Warning "Build installed successfully, but offline precompile failed: $_. Existing rollback: $backup" }
    } else { Write-Host 'Offline precompile skipped by request.' }
} finally {
    $lock.Dispose()
}

        $actualIndex = $actualIndex -creplace $docStage, '100644 <reviewed-context> 2 docs/environment-variables.md'
        $expectedIndex = $expectedIndex -creplace $docStage, '100644 <reviewed-context> 2 docs/environment-variables.md'
    }
    if ($actualIndex -cne $expectedIndex) {
        return $false
    }
    $paths = @($unmerged | ForEach-Object { ($_ -split "`t", 2)[1] } | Select-Object -Unique)
    Write-Host "Resolving PR #$PrNumber. $($resolution.Reason)"
    $side = '--ours'
    if ($resolution.UseIncoming) { $side = '--theirs' }
    Invoke-Checked git (@('checkout', $side, '--') + $paths) | Out-Host
    Invoke-Checked git (@('add', '--') + $paths) | Out-Host
    if (-not $resolution.Patch) { return $true }

    $patchFile = [System.IO.Path]::GetTempFileName()
    try {
        $patch = ($resolution.Patch -replace "`r`n", "`n") + "`n"
        [System.IO.File]::WriteAllText($patchFile, $patch, [System.Text.UTF8Encoding]::new($false))
        Invoke-Checked git @('apply', '--cached', '--whitespace=nowarn', $patchFile) | Out-Host
        Invoke-Checked git (@('restore', '--worktree', '--') + $paths) | Out-Host
    } finally {
        Remove-Item -LiteralPath $patchFile -ErrorAction SilentlyContinue
    }
    return $true
}

# Targeted ports of the two DILIH commits. Never replace the existing PR-modified files wholesale.
function Edit-LarpSource {
    param([string]$Path, [string]$Old, [string]$New)
    $full = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)
    $original = [IO.File]::ReadAllText($full)
    $lf = $original.Replace("`r`n", "`n")
    $oldLf = $Old.Replace("`r`n", "`n")
    $newLf = $New.Replace("`r`n", "`n")
    $at = $lf.IndexOf($oldLf, [StringComparison]::Ordinal)
    if ($at -lt 0 -or $at -ne $lf.LastIndexOf($oldLf, [StringComparison]::Ordinal)) {
        throw "Port anchor missing or ambiguous in $Path; refusing to overwrite unrelated changes. Anchor: $Old"
    }
    $lf = $lf.Substring(0, $at) + $newLf + $lf.Substring($at + $oldLf.Length)
    if ($original.Contains("`r`n")) { $lf = $lf.Replace("`n", "`r`n") }
    [IO.File]::WriteAllText($full, $lf, [Text.UTF8Encoding]::new($false))
    Invoke-Checked git @('add', '--', $Path) | Out-Host
}

function Add-LarpSource {
    param([string]$Path, [string]$Text)
    $full = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)
    $original = [IO.File]::ReadAllText($full)
    $lf = $original.Replace("`r`n", "`n").TrimEnd("`n") + "`n`n" + $Text.Replace("`r`n", "`n").TrimEnd("`n") + "`n"
    if ($original.Contains("`r`n")) { $lf = $lf.Replace("`n", "`r`n") }
    [IO.File]::WriteAllText($full, $lf, [Text.UTF8Encoding]::new($false))
    Invoke-Checked git @('add', '--', $Path) | Out-Host
}

function Apply-LarpTexturePort {
    param([string]$Commit)
    # Use the exact pinned fork diff for the texture implementation, its tests, the host drain,
    # and the new cullfirst module. Exclude the one hunk touching #1534's scratch-buffer code.
    $paths = @(
        'crates/larp-gpu/src/cullfirst.rs',
        'crates/larp-gpu/src/host.rs',
        'crates/larp-gpu/src/lib.rs',
        'crates/larp-gpu/src/texevents.rs',
        'crates/larp-gpu/src/texlevels.rs',
        'crates/larp-gpu/src/texture.rs'
    )
    $diff = (Invoke-Checked git (@('diff', '--no-ext-diff', '--no-color', '--full-index', '--binary', "${Commit}^", $Commit, '--') + $paths)) -join "`n"
    $diff += "`n"
    # Match a complete hunk, including its context. Keep all other hunks byte-for-byte.
    $pattern = '(?ms)^@@ [^\n]*\n(?:(?!^@@ |^diff --git )[^\n]*\n)*'
    $hunks = @([regex]::Matches($diff, $pattern) | Where-Object {
        $_.Value.Contains('fn with_runs<R>') -and $_.Value.Contains('let mut missing = 0;')
    })
    if ($hunks.Count -ne 1) { throw 'Unexpected texture patch layout; expected exactly one with_runs hunk.' }
    $diff = $diff.Remove($hunks[0].Index, $hunks[0].Length)
    $tmp = [IO.Path]::GetTempFileName()
    try {
        [IO.File]::WriteAllText($tmp, $diff, [Text.UTF8Encoding]::new($false))
        Invoke-Checked git @('apply', '--cached', '--check', '-C1', '--whitespace=nowarn', $tmp) | Out-Host
        Invoke-Checked git @('apply', '--cached', '-C1', '--whitespace=nowarn', $tmp) | Out-Host
        Invoke-Checked git (@('restore', '--worktree', '--') + $paths) | Out-Host
    } finally { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue }

    $tex = 'crates/larp-gpu/src/texevents.rs'
    # A separate comment hunk can already have been applied by git.
    # The operational edits are independent of prose; restrict them to with_runs.
    $texPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($tex)
    $texRaw = [IO.File]::ReadAllText($texPath)
    $texLf = $texRaw.Replace("`r`n", "`n")
    $runPattern = '(?ms)^fn with_runs<R>\([^\n]*\n.*?^\}'
    $runMatches = [regex]::Matches($texLf, $runPattern)
    if ($runMatches.Count -ne 1) { throw 'Expected exactly one with_runs function' }
    $run = $runMatches[0].Value
    $updated = $run
    $attribute = '        #[cfg_attr(not(feature = "diagnostics"), allow(unused_mut))]' + "`n"
    if ($updated.Contains($attribute)) { $updated = $updated.Replace($attribute, '') }
    $oldMissing = @'
                #[cfg(feature = "diagnostics")]
                {
                    missing += (len as u64).saturating_sub(crate::texture::mapped_bytes(from as *const u8, len));
                }
'@
    $newMissing = @'
                if cfg!(feature = "diagnostics") || filled_on() {
                    missing += (len as u64).saturating_sub(crate::texture::mapped_bytes(from as *const u8, len));
                }
'@
    $oldMissing = $oldMissing.Replace("`r`n", "`n")
    $newMissing = $newMissing.Replace("`r`n", "`n")
    if ($updated.Contains($oldMissing)) { $updated = $updated.Replace($oldMissing, $newMissing) }
    if (-not $updated.Contains($newMissing) -or -not $updated.Contains('let mut missing = 0;') -or
        -not $updated.Contains('shrink_read_scratch(&mut read)') -or -not $updated.Contains('MAX_RETAINED_READ')) {
        throw 'The filled-level read accounting or PR 1534 scratch-buffer invariant is missing'
    }
    if ($updated -cne $run) { Edit-LarpSource $tex $run $updated }
    # Use existing containers rather than add fields to every Shader constructor (#1108).
    $old = @'
    if hashes.is_empty() {
        return None;
    }
    shaders
'@
    $new = @'
    if hashes.is_empty() {
        return None;
    }
    if crate::cullfirst::on() && shaders.iter().any(|s| crate::cullfirst::of_container(s.stage, &s.container)) {
        return None;
    }
    shaders
'@
    Edit-LarpSource 'crates/larp-gpu/src/pipeline.rs' $old $new
    # Critical culling chains bypass the budget entirely. Keep all existing branches for other pipelines.
    $old = @'
        start(p, REQUESTED);
        match budgeted_wait(
'@
    $new = @'
        start(p, REQUESTED);
        if crate::cullfirst::on() && p.shaders.iter().any(|s| crate::cullfirst::of_container(s.stage, &s.container)) {
            wait_for(p, frame);
            return p.made.get()?.as_ref();
        }
        match budgeted_wait(
'@
    Edit-LarpSource 'crates/larp-gpu/src/pipeline/make.rs' $old $new
    # The PR #1534 retained-scratch cap must still be present after the port.
    $texText = [IO.File]::ReadAllText($ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($tex))
    foreach ($marker in @('MAX_RETAINED_READ', 'shrink_read_scratch(&mut read)', 'filled_watch()', 'q.remakes')) {
        if (-not $texText.Contains($marker)) { throw "Missing texture invariant: $marker" }
    }
}

function Apply-LarpPrecompilePort {
    $app = 'apps/larp/src/main.rs'
    Edit-LarpSource $app "mod pieces;`nmod run;" "mod pieces;`nmod precompile;`nmod run;"
    $old = @'
    /// Show the paths the environment gives (`LARP_GAME_DIR`,
'@
    $new = @'
    /// Compile the shaders and recorded pipelines into the game caches before play.
    Precompile {
        /// Files or folders containing shader containers; omit for recorded pipelines only.
        paths: Vec<PathBuf>,
        /// Only previously drawn graphics, their recorded quad variants, and compute pipelines.
        #[arg(long)]
        used_only: bool,
        /// Return immediately when the completion stamp matches.
        #[arg(long)]
        if_needed: bool,
        /// Number of workers (1-64).
        #[arg(long, value_parser = clap::value_parser!(u16).range(1..=64))]
        jobs: Option<u16>,
    },
    /// Show the paths the environment gives (`LARP_GAME_DIR`,
'@
    Edit-LarpSource $app $old $new
    Edit-LarpSource $app '        Command::Config => show_config(),' @'
        Command::Precompile { paths, used_only, if_needed, jobs } => {
            precompile::run(paths, used_only, if_needed, jobs.map(usize::from))
        }
        Command::Config => show_config(),
'@
    Edit-LarpSource 'apps/larp/src/run.rs' 'fn pipelines_dir(cfg: &larp_core::Config, settings: &Path)' 'pub(crate) fn pipelines_dir(cfg: &larp_core::Config, settings: &Path)'
    Edit-LarpSource 'crates/larp-gpu/src/pipeline.rs' 'mod make;' "mod make;`npub mod precompile;"
    Edit-LarpSource 'crates/larp-hle/src/modules/d3d12x.rs' 'pub use larp_gpu::shader_replace;' "pub use larp_gpu::shader_replace;`npub use larp_gpu::pipeline::precompile;"
    Edit-LarpSource 'crates/larp-gpu/src/pipeline/make.rs' 'fn left_out(shaders: &[Arc<Shader>])' 'pub(super) fn left_out(shaders: &[Arc<Shader>])'
    Add-LarpSource 'crates/larp-gpu/src/shader_cache.rs' @'
/// Translation cache identity for the offline precompiler.
pub(crate) fn key_hex() -> String {
    build().iter().map(|b| format!("{b:02x}")).collect()
}
'@
    # Offline workers synchronously persist their blobs, serialized at the file writer.
    # Do NOT weaken the gameplay writer's 64 MiB budget or its nonblocking behavior.
    $blobs = 'crates/larp-gpu/src/pipeline/blobs.rs'
    $old = @'
fn keep(store: &Store, name: &str, blob: Arc<[u8]>, replace: bool) {
    keep_with_sender(store, BudgetRef::Static(&WRITER_BUDGET), writer(), name, blob, replace);
}
'@
    $new = @'
fn keep(store: &Store, name: &str, blob: Arc<[u8]>, replace: bool) {
    if PRECOMPILE.load(Relaxed) {
        if let Some(dir) = &store.entries {
            let _guard = PRECOMPILE_WRITER.lock().unwrap_or_else(|e| e.into_inner());
            write(dir, name, &blob, replace);
            return;
        }
    }
    keep_with_sender(store, BudgetRef::Static(&WRITER_BUDGET), writer(), name, blob, replace);
}
'@
    Edit-LarpSource $blobs $old $new
    Add-LarpSource $blobs @'
static PRECOMPILE: std::sync::atomic::AtomicBool = std::sync::atomic::AtomicBool::new(false);
static PRECOMPILE_WRITER: Mutex<()> = Mutex::new(());

pub(super) fn precompile_mode(on: bool) { PRECOMPILE.store(on, Relaxed); }

pub(super) fn precompile_folder() -> Option<PathBuf> { store()?.entries.clone() }

pub(super) fn precompile_failures() -> u64 {
    COUNTS.write_failed.load(Relaxed) + COUNTS.blob_failed.load(Relaxed) + COUNTS.dropped.load(Relaxed)
}

pub(super) fn precompile_flush(limit: Duration) -> bool {
    let began = Instant::now();
    while COUNTS.queue.load(Relaxed) > 0 && began.elapsed() < limit {
        std::thread::sleep(Duration::from_millis(20));
    }
    COUNTS.queue.load(Relaxed) == 0
}
'@
    $modules = @{
        'apps/larp/src/precompile.rs' = 'larp-precompile-app.rs'
        'crates/larp-gpu/src/pipeline/precompile.rs' = 'larp-precompile-gpu.rs'
    }
    foreach ($path in $modules.Keys) {
        if (Test-Path -LiteralPath $path) { throw "Unexpected existing module: $path" }
        Copy-Item -LiteralPath (Join-Path $PSScriptRoot $modules[$path]) -Destination $path
        Invoke-Checked git @('add', '--', $path) | Out-Host
    }
}


function Invoke-InstalledPrecompile {
    param([string]$Exe, [string]$Root, [int]$Jobs)
    $help = @(& $Exe --help)
    if ($LASTEXITCODE -ne 0) { throw 'Could not inspect installed larp CLI.' }
    if (-not ($help -match '^\s+precompile\s')) {
        Write-Host 'Offline precompile command unavailable; skipping.'
        return
    }
    if (Get-Process -Name 'larp' -ErrorAction SilentlyContinue) {
        throw 'Close LARP before offline precompile.'
    }
    $gameFile = Join-Path $Root 'game-dir.txt'
    if (-not (Test-Path -LiteralPath $gameFile -PathType Leaf)) { throw "Missing $gameFile" }
    $titleDir = (Get-Content -LiteralPath $gameFile -Encoding UTF8 -TotalCount 1).Trim()
    if (-not (Test-Path -LiteralPath (Join-Path $titleDir 'game_scarlett_master.exe') -PathType Leaf)) {
        throw "Invalid game directory in $gameFile"
    }
    $archives = @(Get-ChildItem -LiteralPath $titleDir -Recurse -File -Filter 'shaders.rpf' -ErrorAction Stop)
    if ($archives.Count -eq 0) { Write-Warning 'No shaders.rpf found; precompiling recorded pipelines only.' }
    $saved = @{}
    foreach ($entry in Get-ChildItem env:LARP_*) { $saved[$entry.Name] = $entry.Value }
    Push-Location -LiteralPath $Root
    try {
        # Use the normal launcher cache/model paths without executing launch.ps1.
        Get-ChildItem env:LARP_* | ForEach-Object { Remove-Item "env:$($_.Name)" }
        $env:LARP_GAME_DIR = $titleDir
        $env:LARP_CACHE_DIR = Join-Path $Root 'cache'
        $env:LARP_DATA_DIR = Join-Path $Root 'data'
        $env:LARP_DLSS_PATH = Join-Path (Split-Path -Parent $Exe) 'dlss'
        $env:LARP_FSR_PATH = Join-Path (Split-Path -Parent $Exe) 'fsr'
        if ($saved.ContainsKey('LARP_PIPELINE_CACHE_DIR')) {
            $env:LARP_PIPELINE_CACHE_DIR = $saved['LARP_PIPELINE_CACHE_DIR']
        }
        $logDir = Join-Path $Root 'logs'
        New-Item -ItemType Directory -Force -Path $logDir | Out-Null
        $log = Join-Path $logDir 'precompile.log'
        $arguments = @('precompile', '--if-needed', '--jobs', "$Jobs")
        $arguments += @($archives | ForEach-Object { $_.FullName })
        Write-Host "Offline shader/pipeline precompile ($Jobs workers); log: $log"
        $previous = $ErrorActionPreference
        try {
            $ErrorActionPreference = 'Continue'
            & $Exe @arguments 2>&1 | ForEach-Object { "$_" } | Tee-Object -LiteralPath $log
            $code = $LASTEXITCODE
        } finally { $ErrorActionPreference = $previous }
        if ($code -ne 0) { throw "Offline precompile exited $code. See $log" }
        if (Select-String -LiteralPath $log -Pattern 'precompile: incomplete|precompile: no selected pipeline recipes' -Quiet) {
            Write-Warning "Offline precompile incomplete or catalog empty. See $log; rerun after gameplay creates recipes."
        } else { Write-Host 'Offline precompile finished. See summary for compiled/cached/failed counts.' }
    } finally {
        Get-ChildItem env:LARP_* | ForEach-Object { Remove-Item "env:$($_.Name)" }
        foreach ($name in $saved.Keys) { [Environment]::SetEnvironmentVariable($name, $saved[$name], 'Process') }
        Pop-Location
    }
}

function Assert-StrippedWindowsExe {
    param([string]$Path, [switch]$RemoveCodeView)

    $access = [System.IO.FileAccess]::Read
    if ($RemoveCodeView) { $access = [System.IO.FileAccess]::ReadWrite }
    $stream = [System.IO.File]::Open($Path, [System.IO.FileMode]::Open, $access, [System.IO.FileShare]::Read)
    $reader = [System.IO.BinaryReader]::new($stream)
    try {
        $file = $reader.BaseStream
        if ($reader.ReadUInt16() -ne 0x5A4D) { throw "Missing DOS header in $Path." }
        $file.Position = 0x3c
        $peOffset = $reader.ReadUInt32()
        $file.Position = $peOffset
        if ($reader.ReadUInt32() -ne 0x4550 -or $reader.ReadUInt16() -ne 0x8664) {
            throw "Expected a Windows x64 PE executable at $Path."
        }
        $sectionCount = $reader.ReadUInt16()
        $file.Position = $peOffset + 12
        if ($reader.ReadUInt32() -ne 0 -or $reader.ReadUInt32() -ne 0) {
            throw "The executable contains a COFF symbol table: $Path."
        }
        $optionalHeaderSize = $reader.ReadUInt16()
        $optionalHeader = $peOffset + 24
        $file.Position = $optionalHeader
        if ($optionalHeaderSize -lt 112 -or $reader.ReadUInt16() -ne 0x20b) {
            throw "Invalid PE32+ optional header in $Path."
        }

        $file.Position = $optionalHeader + 108
        if ($reader.ReadUInt32() -le 6) { return }
        if ($optionalHeaderSize -lt 168) { throw "Truncated PE debug directory entry in $Path." }
        $file.Position = $optionalHeader + 160
        $debugRva = $reader.ReadUInt32()
        $debugSize = $reader.ReadUInt32()
        if ($debugRva -eq 0 -and $debugSize -eq 0) { return }
        if ($debugRva -eq 0 -or $debugSize -eq 0 -or ($debugSize % 28) -ne 0) {
            throw "Invalid PE debug directory in $Path."
        }

        $sections = @(
            for ($i = 0; $i -lt $sectionCount; $i++) {
                $file.Position = $optionalHeader + $optionalHeaderSize + (40 * $i) + 12
                [pscustomobject]@{
                    Rva = [long]$reader.ReadUInt32()
                    Size = [long]$reader.ReadUInt32()
                    Offset = [long]$reader.ReadUInt32()
                }
            }
        )
        $debugSection = $sections | Where-Object {
            $debugRva -ge $_.Rva -and ($debugRva + [long]$debugSize) -le ($_.Rva + $_.Size)
        } | Select-Object -First 1
        if (-not $debugSection) { throw "Could not map the PE debug directory in $Path." }
        $debugOffset = $debugSection.Offset + ($debugRva - $debugSection.Rva)
        $debugEnd = $debugOffset + $debugSize
        if ($debugEnd -gt $file.Length) { throw "Truncated PE debug directory in $Path." }

        $codeViewRecords = @(
            for ($entry = $debugOffset; $entry -lt $debugEnd; $entry += 28) {
                $file.Position = $entry + 12
                $kind = $reader.ReadUInt32()
                # These entries are empty or carry linker metadata.
                if ($kind -in 0, 12, 13, 14, 16, 20) { continue }
                if ($kind -ne 2 -or -not $RemoveCodeView) {
                    throw "The executable contains PE debug data (type $kind): $Path."
                }

                $size = [long]$reader.ReadUInt32()
                $rva = [long]$reader.ReadUInt32()
                $offset = [long]$reader.ReadUInt32()
                $end = $offset + $size
                $section = $sections | Where-Object {
                    $offset -ge $_.Offset -and $end -le ($_.Offset + $_.Size) -and
                        $rva -eq ($_.Rva + $offset - $_.Offset)
                } | Select-Object -First 1
                if (-not $section -or $size -lt 16 -or $end -gt $file.Length -or
                    ($offset -lt $debugEnd -and $end -gt $debugOffset)) {
                    throw "Invalid CodeView record in $Path."
                }
                $file.Position = $offset
                $signature = $reader.ReadUInt32()
                # MSVC CodeView records store a PDB reference (RSDS or NB10).
                if ($signature -notin 0x53445352, 0x3031424e) {
                    throw "Unrecognized CodeView record in $Path."
                }
                [pscustomobject]@{ Entry = $entry; Offset = $offset; Size = $size }
            }
        )
        if ($codeViewRecords.Count -eq 0) { return }

        # The certificate table uses a file offset. Never rewrite a signed image.
        $file.Position = $optionalHeader + 144
        if ($reader.ReadUInt32() -ne 0 -or $reader.ReadUInt32() -ne 0) {
            throw "Cannot remove CodeView records from a signed executable: $Path."
        }
        $zeros = [byte[]]::new(4096)
        foreach ($record in $codeViewRecords) {
            $file.Position = $record.Entry
            $file.Write($zeros, 0, 28)
            $file.Position = $record.Offset
            for ($remaining = $record.Size; $remaining -gt 0; $remaining -= $length) {
                $length = [int][Math]::Min($remaining, $zeros.Length)
                $file.Write($zeros, 0, $length)
            }
        }
        # Clear the obsolete checksum. It is optional for this unsigned user-mode executable.
        $file.Position = $optionalHeader + 64
        $file.Write($zeros, 0, 4)
        Write-Host "Removed $($codeViewRecords.Count) residual CodeView PDB reference(s) from the release copy."
    } finally {
        $reader.Dispose()
    }
}

if ($PatchOnly -and ($BuildOnly -or $RunTests)) {
    throw '-PatchOnly cannot be combined with -BuildOnly or -RunTests.'
}
$rrPatchPath = Join-Path $PSScriptRoot 'RicerBoy-DropItLikeItsHot-commit-5e7292bb73a159731933d811bf557787719bd534.patch'
if (-not (Test-Path -LiteralPath $rrPatchPath -PathType Leaf)) {
    throw "Save RicerBoy-DropItLikeItsHot-commit-5e7292bb73a159731933d811bf557787719bd534.patch beside this updater. Expected it at $rrPatchPath."
}

foreach ($supportFile in @('larp-precompile-app.rs', 'larp-precompile-gpu.rs')) {
    if (-not (Test-Path -LiteralPath (Join-Path $PSScriptRoot $supportFile) -PathType Leaf)) {
        throw "Missing port module: $supportFile. Extract the complete updater package."
    }
}

$requiredCommands = @('git')
if (-not $PatchOnly) { $requiredCommands += 'cargo' }
foreach ($command in $requiredCommands) {
    if (-not (Get-Command -Name $command -CommandType Application -ErrorAction SilentlyContinue)) {
        throw "Cannot find $command. Run from Developer PowerShell for VS 2022 with Git and Rust available."
    }
}

if ([string]::IsNullOrWhiteSpace($GameRoot)) {
    $GameRoot = 'D:\Games\Grand Theft Auto VI\CNF-Larp'
}
if ([string]::IsNullOrWhiteSpace($SourceRoot)) {
    $SourceRoot = 'D:\work\larp-updater-source-custom\build'
}
if (-not (Test-Path -LiteralPath $GameRoot -PathType Container)) {
    throw "Cannot find the LARP folder '$GameRoot'. Pass the folder that contains bin with -GameRoot."
}
$GameRoot = (Get-Item -LiteralPath $GameRoot).FullName
Write-Host "LARP install: $GameRoot"
Write-Host "Source checkout: $SourceRoot"
$bin = Join-Path $GameRoot 'bin'
$installedExe = Join-Path $bin 'larp.exe'
$installedShaders = Join-Path $bin 'shader-replace'
if (-not (Test-Path -LiteralPath $installedExe -PathType Leaf) -or
    -not (Test-Path -LiteralPath $installedShaders -PathType Container)) {
    throw "Expected an existing LARP runtime with bin\larp.exe and bin\shader-replace under $GameRoot."
}

$SourceRoot = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($SourceRoot)
$lockPath = Join-Path $GameRoot '.larp-update.lock'
try {
    $lock = [System.IO.FileStream]::new(
        $lockPath, [System.IO.FileMode]::OpenOrCreate, [System.IO.FileAccess]::ReadWrite,
        [System.IO.FileShare]::None, 4096, [System.IO.FileOptions]::DeleteOnClose
    )
} catch {
    throw "Could not lock the updater for $GameRoot. Check for another update or a permissions problem. $($_.Exception.Message)"
}

try {
    if (-not (Test-Path -LiteralPath $SourceRoot)) {
        New-Item -ItemType Directory -Path (Split-Path -Parent $SourceRoot) -Force | Out-Null
        Invoke-Checked git @('clone', '--branch', 'main', '--single-branch', $repository, $SourceRoot)
    }
    if (-not (Test-Path -LiteralPath (Join-Path $SourceRoot '.git'))) {
        throw "The source path already exists and is not a Git checkout. Choose a fresh -SourceRoot."
    }

    Push-Location -LiteralPath $SourceRoot
    try {
        $origin = Invoke-Checked git @('remote', 'get-url', 'origin')
        if ($origin -notin @($repository, $legacyRepository)) {
            throw "Unexpected Git origin in $SourceRoot ($origin). Choose a fresh -SourceRoot."
        }
        if (Invoke-Checked git @('status', '--porcelain')) {
            throw "There are local changes in $SourceRoot. Use a clean checkout or a fresh -SourceRoot."
        }

        # Fetch main and every PR together so a failed fetch cannot mix generations.
        $refspecs = @("+refs/heads/main:${mainRef}")
        $refspecs += foreach ($prNumber in ($prNumbers + $performancePrs)) {
            $remoteRef = "refs/pull/$prNumber/head"
            "+${remoteRef}:refs/remotes/origin/pr/$prNumber"
        }
        Invoke-Checked git (@('fetch', '--atomic', $repository) + $refspecs)
        $dilihRefspecs = foreach ($dilihCommit in $dilihCommits) {
            "+${dilihCommit}:refs/larp-updater/dilih/$dilihCommit"
        }
        Invoke-Checked git (@('fetch', '--atomic', '--no-tags', $dilihRepository) + $dilihRefspecs)
        $fork205Ref = 'refs/larp-updater/dilih/pr/205'
        Invoke-Checked git @('fetch', '--no-tags', $dilihRepository, "+refs/pull/205/head:${fork205Ref}")
        $fork205Head = Invoke-Checked git @('rev-parse', $fork205Ref)
        Write-Host "DropItLikeItsHot PR #205 head: $fork205Head"
        $extraForkPrs = @{ 197 = 'f61a37457a3fa3777116da026d520c2f98a3f360'; 108 = 'd5c3a192b7ebe4310fbd692a92304dd2d1267daa' }
        foreach ($number in @(197, 108)) {
            $localRef = "refs/larp-updater/dilih/pr/$number"
            Invoke-Checked git @('fetch', '--no-tags', $dilihRepository, "+refs/pull/$number/head:${localRef}")
            $liveHead = Invoke-Checked git @('rev-parse', $localRef)
            Write-Host "DropItLikeItsHot PR #$number head: $liveHead"
            if ($liveHead -ne $extraForkPrs[$number]) {
                throw "Fork PR #$number changed to $liveHead; refresh its reviewed targeted port."
            }
        }
        $extraForkCommits = @('c1b903f36dedec2bd14ef5f8d8454bbbc4148a52', '96212805248c2b83531fc4c0b1dab54c24e73082')
        foreach ($extraCommit in $extraForkCommits) {
            Invoke-Checked git @('fetch', '--no-tags', $dilihRepository, "+${extraCommit}:refs/larp-updater/dilih/$extraCommit")
        }
        $mainCommit = Invoke-Checked git @('rev-parse', $mainRef)
        Invoke-Checked git @('switch', '--detach', $mainCommit)
        Write-Host "Main commit: $mainCommit"

        $gitIdentity = @(
            '-c', 'user.name=LARP Custom Updater',
            '-c', 'user.email=larp-custom@localhost',
            '-c', 'commit.gpgsign=false'
        )
        foreach ($prNumber in $prNumbers) {
            $prCommit = Invoke-Checked git @('rev-parse', "refs/remotes/origin/pr/$prNumber")
            Write-Host "Applying PR #$prNumber at $prCommit"
            $message = "Apply LARP PR #$prNumber"
            try {
                Invoke-Checked git ($gitIdentity + @('merge', '--no-edit', '--no-ff', '-m', $message, $prCommit))
            } catch {
                $mergeError = $_
                $mergeHead = Invoke-Checked git @('rev-parse', '--git-path', 'MERGE_HEAD')
                if (-not (Test-Path -LiteralPath $mergeHead)) { throw }
                try {
                    if (-not (Resolve-KnownPrMerge -PrNumber $prNumber)) { throw $mergeError }
                    Invoke-Checked git ($gitIdentity + @('commit', '-m', $message))
                } catch {
                    $resolutionError = $_
                    Write-Host "Unresolved PR #$prNumber; index stages and conflict diff follow:"
                    & git ls-files -u
                    & git diff --cc --no-ext-diff
                    Invoke-Checked git @('merge', '--abort')
                    throw "Could not apply PR #$prNumber to the custom stack. No build or install was attempted. $resolutionError"
                }
            }
        }

        Write-Host 'Checking the DropItLikeItsHot DLSS Ray Reconstruction patch.'
        $rrTempPatch = [IO.Path]::GetTempFileName()
        try {
            # Git for Windows may check out patch archives as CRLF. Git apply
            # expects LF patch records, irrespective of the checkout settings.
            $rrText = [IO.File]::ReadAllText($rrPatchPath).Replace("`r`n", "`n")
            [IO.File]::WriteAllText($rrTempPatch, $rrText, [Text.UTF8Encoding]::new($false))
            # The archived RR port includes full preimage blob IDs. Try an exact
            # application first, then a real three-way merge with the current PR stack.
            # Never accept a partial patch or overwrite a conflicting source file.
            & git apply --check --index -- $rrTempPatch
            if ($LASTEXITCODE -eq 0) {
                Invoke-Checked git @('apply', '--index', '--', $rrTempPatch)
            } else {
                Write-Host 'DLSS RR: exact context changed; attempting a three-way application.'
                Invoke-Checked git @('apply', '--3way', '--index', '--', $rrTempPatch)
            }
            if (@(Invoke-Checked git @('ls-files', '-u')).Count -ne 0) {
                throw 'Unresolved DLSS RR index entries remain.'
            }
            Invoke-Checked git @('diff', '--cached', '--check') | Out-Host
        } catch {
            $rrError = $_
            Write-Host 'Unresolved DLSS RR port; index stages and conflict diff follow:'
            & git ls-files -u
            & git diff --cc --no-ext-diff
            Invoke-Checked git @('reset', '--hard', 'HEAD') | Out-Host
            throw "The DLSS Ray Reconstruction patch did not apply to the merged PR stack. Build and install were skipped. $rrError"
        } finally {
            Remove-Item -LiteralPath $rrTempPatch -Force -ErrorAction SilentlyContinue
        }
        Invoke-Checked git ($gitIdentity + @(
            'commit', '-m', 'Port DropItLikeItsHot DLSS Ray Reconstruction',
            '-m', 'Source: RicerBoy/DropItLikeItsHot@5e7292bb73a159731933d811bf557787719bd534'
        ))

        $pickOptions = $gitIdentity + @('-c', 'core.editor=true', '-c', 'rerere.enabled=false')
        foreach ($dilihCommit in $dilihCommits) {
            if ($dilihCommit -in @('dae497b13d5ff054c4841e0941eb4e80e16d3aec', 'f0fcc23866c091b89c2273b7b5a88497009fa0bf')) {
                Write-Host "Porting DropItLikeItsHot $dilihCommit onto the current custom stack"
                try {
                    if ($dilihCommit.StartsWith('dae497b1')) {
                        Apply-LarpTexturePort -Commit $dilihCommit
                        $message = 'Port DILIH filled texture levels and culling waits'
                    } else {
                        Apply-LarpPrecompilePort
                        $message = 'Port DILIH offline pipeline precompile to current catalog and cache APIs'
                    }
                    Invoke-Checked git @('diff', '--cached', '--check') | Out-Host
                    Invoke-Checked git ($gitIdentity + @('commit', '-m', $message, '-m', "Adapted from RicerBoy/DropItLikeItsHot@$dilihCommit (GPL-3.0-or-later).")) | Out-Host
                } catch {
                    $portError = $_
                    Invoke-Checked git @('reset', '--hard', 'HEAD') | Out-Host
                    throw "Could not port $dilihCommit. No build or install was attempted. $portError"
                }
                continue
            }
            Write-Host "Cherry-picking DropItLikeItsHot $dilihCommit"
            try {
                Invoke-Checked git ($pickOptions + @('cherry-pick', '-x', $dilihCommit))
            } catch {
                $pickError = $_
                $pickHead = Invoke-Checked git @('rev-parse', '--git-path', 'CHERRY_PICK_HEAD')
                if (-not (Test-Path -LiteralPath $pickHead)) { throw }
                try {
                    $unmerged = @(Invoke-Checked git @('diff', '--name-only', '--diff-filter=U'))
                    $forkDocs = @('CHANGELOG.md', 'CREDITS.md', 'README.md')
                    if ($dilihCommit -eq $dilihHdrCommit -and
                        ($unmerged -join "`n") -ceq ($forkDocs -join "`n")) {
                        Write-Host 'Resolving the HDR cherry-pick. Keep the LARP README and the incoming HDR code.'
                        Invoke-Checked git @('rm', '--', 'CHANGELOG.md', 'CREDITS.md')
                        Invoke-Checked git @('restore', '--source=HEAD', '--staged', '--worktree', '--', 'README.md')
                    } else {
                        throw $pickError
                    }
                    if (@(Invoke-Checked git @('ls-files', '-u')).Count -gt 0) {
                        throw 'Unmerged index entries remain.'
                    }
                    Invoke-Checked git ($pickOptions + @('cherry-pick', '--continue'))
                } catch {
                    $resolutionError = $_
                    Write-Host "Unresolved cherry-pick $dilihCommit; index stages and conflict diff follow:"
                    & git ls-files -u
                    & git diff --cc --no-ext-diff
                    Invoke-Checked git ($pickOptions + @('cherry-pick', '--abort'))
                    throw "Could not apply DropItLikeItsHot $dilihCommit. No build or install was attempted. $resolutionError"
                }
            }
        }

        # Apply the selected fork PR's actual change, not its unrelated branch ancestry.
        # Current PR 205 is a single-commit change. Future revisions with another
        # history need review rather than accidentally importing a fork release.
        $reviewed205 = '36a3a3d6cdbd75a8f420b7a9dd77eba830eba32a'
        if ($fork205Head -ne $reviewed205) {
            throw "DropItLikeItsHot PR #205 has changed to $fork205Head; refresh its targeted port before building."
        }
        $patch205 = Join-Path $PSScriptRoot 'RicerBoy-DropItLikeItsHot-PR205.patch'
        $tmp205 = [IO.Path]::GetTempFileName()
        try {
            # Apply the three functional hunks; append the regression test at
            # file scope because upstream has additional overlay tests.
            $text205 = [IO.File]::ReadAllText($patch205).Replace("`r`n", "`n")
            $testPattern205 = '(?ms)^@@ [^\n]*\n(?:(?!^@@ |^diff --git )[^\n]*\n)*'
            $tests205 = @([regex]::Matches($text205, $testPattern205) | Where-Object { $_.Value.Contains('+mod hdr_encode_tests {') })
            if ($tests205.Count -ne 1) { throw 'Unexpected PR 205 test hunk' }
            $test205 = (($tests205[0].Value -split "`n") | Where-Object { $_.StartsWith('+') } | ForEach-Object { $_.Substring(1) }) -join "`n"
            $test205 = $test205.Replace('Picture { width, height, pixels }', 'Picture { width, height, pixels, rgba: None }')
            $code205 = $text205.Remove($tests205[0].Index, $tests205[0].Length)
            [IO.File]::WriteAllText($tmp205, $code205, [Text.UTF8Encoding]::new($false))
            Invoke-Checked git @('apply', '--cached', '--check', '-C1', '--whitespace=nowarn', $tmp205) | Out-Host
            Invoke-Checked git @('apply', '--cached', '-C1', '--whitespace=nowarn', $tmp205) | Out-Host
            Invoke-Checked git @('restore', '--worktree', '--', 'crates/larp-gpu/src/overlay.rs') | Out-Host
            Add-LarpSource 'crates/larp-gpu/src/overlay.rs' $test205
            Invoke-Checked git @('diff', '--cached', '--check') | Out-Host
            Invoke-Checked git ($gitIdentity + @('commit', '-m', 'Port DropItLikeItsHot PR #205 HDR overlay encoding cache', '-m', "Source: RicerBoy/DropItLikeItsHot@$fork205Head")) | Out-Host
        } catch {
            $error205 = $_
            Invoke-Checked git @('reset', '--hard', 'HEAD') | Out-Host
            throw "Could not port DropItLikeItsHot PR #205. No build or install attempted. $error205"
        } finally {
            Remove-Item -LiteralPath $tmp205 -Force -ErrorAction SilentlyContinue
        }

        . (Join-Path $PSScriptRoot 'Apply-SelectedForkPorts.ps1')
        Invoke-SelectedForkPorts -GitIdentity $gitIdentity -MigrationRoot $PSScriptRoot

        foreach ($prNumber in $performancePrs) {
            $prCommit = Invoke-Checked git @('rev-parse', "refs/remotes/origin/pr/$prNumber")
            Write-Host "Applying PR #$prNumber at $prCommit"
            $message = "Apply LARP PR #$prNumber"
            try {
                Invoke-Checked git ($gitIdentity + @('merge', '--no-edit', '--no-ff', '-m', $message, $prCommit))
            } catch {
                $mergeError = $_
                $mergeHead = Invoke-Checked git @('rev-parse', '--git-path', 'MERGE_HEAD')
                if (-not (Test-Path -LiteralPath $mergeHead)) { throw }
                try {
                    if (-not (Resolve-KnownPrMerge -PrNumber $prNumber)) { throw $mergeError }
                    Invoke-Checked git ($gitIdentity + @('commit', '-m', $message))
                } catch {
                    $resolutionError = $_
                    Write-Host "Unresolved PR #$prNumber; index stages and conflict diff follow:"
                    & git ls-files -u
                    & git diff --cc --no-ext-diff
                    Invoke-Checked git @('merge', '--abort')
                    throw "Could not apply PR #$prNumber to the custom stack. No build or install was attempted. $resolutionError"
                }
            }
        }

        $commit = Invoke-Checked git @('rev-parse', 'HEAD')
        $shortCommit = $commit.Substring(0, 7)
        if ($PatchOnly) {
            Write-Host "Verified and applied the custom PRs, DLSS RR patch, and DropItLikeItsHot fixes at $commit"
            Write-Host "Source checkout: $SourceRoot"
            return
        }
        Write-Host "Building custom revision: $commit"

        $targetDir = Join-Path $SourceRoot 'target'
        $builtShaders = Join-Path $targetDir 'shader-replace'
        # This is generated build output. Start fresh so removed upstream shaders cannot carry over.
        if (Test-Path -LiteralPath $builtShaders) {
            $shaderDir = Get-Item -LiteralPath $builtShaders -Force
            if ($shaderDir.Attributes -band [System.IO.FileAttributes]::ReparsePoint) {
                throw "Generated shader output is a link. Use a fresh -SourceRoot."
            }
            Remove-Item -LiteralPath $builtShaders -Recurse -Force
        }

        if ($RunTests) {
            Invoke-Checked cargo @('test', '--locked', '--workspace', '--target', $target, '--target-dir', $targetDir)
        }
        # Upstream release emits line tables. Override it for the deployed executable.
        Invoke-Checked cargo @(
            'rustc', '--locked', '--release', '--no-default-features',
            '--config', 'profile.release.opt-level=3',
            '--config', 'profile.release.debug=0',
            '--config', 'profile.release.debug-assertions=false',
            '--config', 'profile.release.strip=true',
            '-p', 'larp', '--bin', 'larp', '--target', $target, '--target-dir', $targetDir,
            '--', '-C', 'link-arg=/DEBUG:NONE'
        )

        $builtExe = Join-Path $targetDir "$target\release\larp.exe"
        if (-not (Test-Path -LiteralPath $builtExe -PathType Leaf) -or
            -not (Test-Path -LiteralPath $builtShaders -PathType Container)) {
            throw 'The build did not produce the expected executable and shader directory.'
        }
        $shaderCount = @(Get-ChildItem -LiteralPath $builtShaders -Recurse -File -Filter '*.dxil').Count
        if ($shaderCount -eq 0) {
            throw 'The build did not produce any replacement shaders.'
        }
        # Preserve Cargo's output. Some link configurations leave a CodeView PDB reference.
        $releaseCopyDir = Join-Path $targetDir 'larp-deploy'
        New-Item -ItemType Directory -Path $releaseCopyDir -Force | Out-Null
        $releaseCopy = Join-Path $releaseCopyDir 'larp.exe'
        Copy-Item -LiteralPath $builtExe -Destination $releaseCopy -Force
        Assert-StrippedWindowsExe -Path $releaseCopy -RemoveCodeView
        Assert-StrippedWindowsExe -Path $releaseCopy
        $builtExe = $releaseCopy
        Write-Host 'Verified Windows x64 executable without debug symbols.'
        $hash = (Get-FileHash -LiteralPath $builtExe -Algorithm SHA256).Hash
    } finally {
        Pop-Location
    }

    if ($BuildOnly) {
        Write-Host "Built executable: $builtExe"
        Write-Host "Generated shaders: $builtShaders"
        Write-Host "SHA-256 $hash"
        return
    }

    if (Get-Process -Name 'larp' -ErrorAction SilentlyContinue) {
        throw 'Close LARP before installing. The build succeeded and the live files were untouched.'
    }

    # Keep staging and backups on the same volume as the live runtime.
    $stamp = Get-Date -Format 'yyyyMMdd-HHmmss-fff'
    $backup = Join-Path $GameRoot "backups\$stamp-$shortCommit"
    $stage = Join-Path $backup 'pending'
    New-Item -ItemType Directory -Path $stage | Out-Null
    Copy-Item -LiteralPath $builtExe -Destination $stage
    Copy-Item -LiteralPath $builtShaders -Destination $stage -Recurse

    $stagedExe = Join-Path $stage 'larp.exe'
    $stagedShaders = Join-Path $stage 'shader-replace'
    if ((Get-FileHash -LiteralPath $stagedExe -Algorithm SHA256).Hash -ne $hash -or
        @(Get-ChildItem -LiteralPath $stagedShaders -Recurse -File -Filter '*.dxil').Count -ne $shaderCount) {
        throw 'The staged copy did not match the build outputs. The live files were untouched.'
    }

    if (Get-Process -Name 'larp' -ErrorAction SilentlyContinue) {
        throw 'LARP started while staging. Close it and rerun the updater.'
    }

    $savedExe = Join-Path $backup 'larp.exe'
    $savedShaders = Join-Path $backup 'shader-replace'
    try {
        Move-Item -LiteralPath $installedExe -Destination $savedExe
        Move-Item -LiteralPath $installedShaders -Destination $savedShaders
        Move-Item -LiteralPath $stagedShaders -Destination $installedShaders
        Move-Item -LiteralPath $stagedExe -Destination $installedExe
        if ((Get-FileHash -LiteralPath $installedExe -Algorithm SHA256).Hash -ne $hash) {
            throw 'The installed executable failed its SHA-256 check.'
        }
    } catch {
        $deployError = $_
        $restoreErrors = @()
        foreach ($item in @(
            @{ Saved = $savedExe; Live = $installedExe; Pending = $stagedExe }
            @{ Saved = $savedShaders; Live = $installedShaders; Pending = $stagedShaders }
        )) {
            try {
                if (Test-Path -LiteralPath $item.Saved) {
                    if (Test-Path -LiteralPath $item.Live) {
                        Move-Item -LiteralPath $item.Live -Destination $item.Pending
                    }
                    Move-Item -LiteralPath $item.Saved -Destination $item.Live
                }
            } catch {
                $restoreErrors += $_.Exception.Message
            }
        }
        if ($restoreErrors.Count) {
            throw "Install failed: $deployError Automatic rollback was incomplete. Recover from $backup. $($restoreErrors -join ' | ')"
        }
        throw "Install failed and the previous installation was restored. $deployError"
    }

    Remove-Item -LiteralPath $stage -ErrorAction SilentlyContinue
    Write-Host "Installed $shortCommit to $bin"
    Write-Host "SHA-256 $hash"
    Write-Host "Rollback copy: $backup"
    if (-not $SkipPrecompile) {
        try { Invoke-InstalledPrecompile -Exe $installedExe -Root $GameRoot -Jobs $PrecompileJobs }
        catch { Write-Warning "Build installed successfully, but offline precompile failed: $_. Existing rollback: $backup" }
    } else { Write-Host 'Offline precompile skipped by request.' }
} finally {
    $lock.Dispose()
}
