@{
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
