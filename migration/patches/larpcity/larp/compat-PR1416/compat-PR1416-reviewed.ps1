@{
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
