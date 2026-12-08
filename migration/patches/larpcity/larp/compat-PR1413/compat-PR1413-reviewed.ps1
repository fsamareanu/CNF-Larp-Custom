@{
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
