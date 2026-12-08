@{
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
