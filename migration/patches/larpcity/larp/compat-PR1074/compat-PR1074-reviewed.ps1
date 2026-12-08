@{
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
@@ -1938,3 +1970,16 @@ mod tests {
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
