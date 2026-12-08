@{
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
