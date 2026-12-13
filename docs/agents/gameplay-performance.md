# Unattended Series X gameplay benchmark

Run from Windows PowerShell 5.1 in an unlocked desktop session. Give the harness the workspace containing `build/larp-traces`, the compatible CNF installation with the prepared save, the candidate executable, and its matching compiled shader pack. The title files remain in their existing location. Each batch stages a private runtime and takes one starting copy of the save and configuration. Each repetition starts from that copy and shares the batch's runtime paths and private cache.

```powershell
.\scripts\tests\Test-GameplayPerformance.ps1 -ValidateOnly
.\scripts\tests\Test-GameplayPerformance.ps1 `
    -WorkspaceRoot 'D:\work\larp-updater-source-custom' `
    -InstallRoot 'D:\path\to\Larp' `
    -Executable 'D:\path\to\candidate\larp.exe' `
    -ShaderPack 'D:\path\to\candidate\shader-replace'
```

Use the same machine, driver, display and starting save for comparisons. To seed the shader and pipeline caches, copy a compatible `cache` directory into a disposable `fixture-*` folder directly below the workspace's sibling `larp-gameplay-fixtures` directory and pass the fixture path with `-Fixture`. LARP's source-tree guard requires the private game data and cache to be outside the workspace. For two warm measurements, use `-Runs 3` in one invocation so the first run can prime the manifest for the stable executable, DLL and replacement shader paths. Classify each run using `warm_manifest_loaded` in its result. A seeded cache alone does not confirm manifest reuse. Keep one capture active at a time and keep the test game open and unminimized. The harness uses copied launcher settings and pins windowed SDR, DLSS Performance, a 60 FPS cap, and frame generation and DLSS 5 NR off. It disables detailed GPU timing and cache trimming for measurement. The normal driver can still manage its own cache.

On NVIDIA, verify the fixture executable's effective application profile before starting a benchmark. A private copy named `larp.exe` can inherit the installed executable's profile and DXCache path by filename. To isolate that cache, register a separate test profile for a benchmark-only executable name and private DXCache, then pass that name as `-FixtureExecutableName`. Profile setup requires Windows administrator rights. Verify the exact test executable and its cache before launch, and keep the installed profile unchanged. Record the new cache identity and warm both comparison arms before scoring. A resumed batch must already contain the staged executable under the chosen name.

The built-in `LARP_INPUT_SCRIPT` sends two **A** presses after the title accepts input. While the pipeline progress bar is visible at the top, the title holds input. The harness captures the warmup window and follows the input-release marker in `play.log`. Use the prepared save where continuing from the main screen starts the autonomous story sequence. Let it run without intervening. The first DLSS feature creation starts the clock. The launcher reuses the current console. The harness keeps the machine awake while allowing the displays to follow Windows power policy. It monitors `play.log`, captures the game window every 30 seconds, and closes only its own process after the final frame batch and screenshot. Review the screenshot series for visible corruption and verify that it depicts the intended scenes. Ask the user to review ambiguous frames.

For focused stutter reproduction, add `-StopOnReproducedStutter`. The harness scores from +3 seconds after DLSS and checks at +140 seconds. Three frames of at least 40 ms or one of at least 80 ms in that window ends the run at the checkpoint. Otherwise, it records through +300 seconds. The initial three seconds remain separately reported. Compare the same time span between runs and use the full route when scoring later scenes. To continue an existing batch, pass `-Fixture` with `-ResumeBatch <batch-id>` and the same candidate executable. This reuses the staged shader pack and starting save and configuration.

Use `-ImprovementTest` to end at +140 seconds even if a candidate eliminates the stutter. Compare +3 to +140 seconds with two confirmed warm baseline runs. Follow the [gameplay pacing priorities](../../AGENTS.md#gameplay-pacing-priorities). Report the first load separately and count every subsequent hitch. Advance a consistent improvement to the five-minute test when the matched runs show no substantive regression in the other goal metrics or image quality. Run the full benchmark without either short-run switch to evaluate the permanent targets.

After an upstream rebase, benchmark clean upstream and the rebased last known-good stack in the same cycle. Record the base, retained changes, and verified upstream equivalents. Compare both on the same route, settings, measurement window, and warm-cache procedure. Start subsequent experiments from the rebased stack.

`LARP_LOG_FRAME_INTERVALS=1` logs chronological base-frame intervals alongside each existing five-second frame summary. It defaults off and is included in the existing runtime-only log prefix for cache matching. Keep it in benchmark runs and leave normal launchers at the default. If upstream provides equivalent per-frame telemetry, retire the local switch and use that telemetry.

To replay the source changes, apply the [input-unlock patch](../../patches/larpcity/larp/PR2702.patch) from [LarpCity PR #2702](https://github.com/larpcity/larp/pull/2702), [merged revision `6f1211db`](https://github.com/larpcity/larp/commit/6f1211dbc32d6c98fb10cb850aa5bf2ff650b7e2), on the recorded source base. Apply the [frame timing patch](../../patches/standalone/CNF-Larp-Custom/compat-automated-gameplay/compat-automated-gameplay.patch) next. Use the checkout's version of the launcher harness with that executable.

The full benchmark scores +5 through +300 seconds after DLSS initialization. It records world-entry gaps separately in the first five seconds. Typical FPS is the reciprocal of the median frame time. The 1% and 0.1% lows are reciprocals of the mean of the slowest `ceil(N × fraction)` frame times. The typical goal requires at least 90% of intervals within 54–60 FPS. The low targets also limit the fractions of frames slower than 40 and 30 FPS to 1% and 0.1%. Score unrounded samples and require at least 1,000 intervals. A gameplay error, absent screenshots, incomplete coverage, or a missed target during a full benchmark exits nonzero. Short comparisons report frame metrics and leave the full benchmark verdict unset. Review and record the visual verdict before calling a run validated.

Each run saves `result.json`, `frame-times.csv` and its logs under `build/larp-traces/<run-id>`. Screenshots go under `build/screenshots/<run-id>` and are exempt from cleanup. Keep the small evidence files. Remove disposable fixture copies and experiment build intermediates when finished. Verify the drive remains above 700 GiB free before staging or starting a run. Never clean the installed game, its cache, or the screenshot archive as part of this workflow.

Keep the original picture quality and 60 FPS cap fixed in all comparisons. The harness checks the recorded launch switches and saves actual DLSS feature identities, including render size, output size and preset, in `dlss_features`. Compare those identities between runs. In addition to the primary five-minute FPS and frame-band gates, compare `frames_over_40_ms` over identical windows. Target at least 10% fewer spikes than the warm baseline. The inclusive `frames_at_least_40_ms` remains in the output for historical comparisons. Target at least 2 ms lower median frame latency using matched per-frame latency measurements on both runs. Record the latency source and endpoints. Report latency as unverified if the data is absent or the methods differ. Present duration and FPS alone do not establish a latency improvement.

## Performance improvement reports

After each measured improvement, use the same side-by-side A/B format. Title the report with the GPU, output resolution, upscaler and preset, route and common scored window. State the frame cap, frame generation, cache state and build identities. Use the matched baseline and candidate from the same route and scoring window. Include all usual metrics, and label each unavailable measurement as “Not captured.” Do not infer peak VRAM from adapter capacity, latency from FPS or time inside Present, or image fidelity from timestamps.

| Metric | Matched baseline | Candidate |
| --- | --- | --- |
| Frames strictly over 40 ms, with change vs baseline | — | — |
| 0.1% low and 1% low FPS | — | — |
| Typical and mean base FPS | — | — |
| Share of frames in the 54–60 FPS band | — | — |
| Median frame time and median window P95 when sampled | — | — |
| Overall P95, P99, and P99.9 frame time | — | — |
| Worst scored frame and separate world-entry hitch | — | — |
| Median and P95 frame latency, with measurement endpoints | — | — |
| Peak VRAM used, with collection method | — | — |

For candidate selection, tolerate at most a 0.1% relative regression in one performance metric when every other goal metric improves by more than 1% in its better direction. Evaluate this from unrounded samples and matched runs. Keep the full target thresholds when scoring completion.

Summarize the target verdict, visual checks, any log errors or new warnings, and whether the candidate was retained. Link the measured artifacts when sharing them is appropriate.

See the [warm-cache checkpoint](performance-checkpoints/series-x-warm-cache.md) for current matched measurements and aggregate plots.
