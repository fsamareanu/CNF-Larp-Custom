@{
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
