# Unattended Series X gameplay benchmark

Run from Windows PowerShell 5.1 in an unlocked desktop session. Give the harness the workspace containing `build/larp-traces`, the compatible CNF installation with the prepared save, the candidate executable, and its matching compiled shader pack. The title files remain in their existing location. The fixture copies the launcher, configuration and save into a private run folder. It shares a private cache between repetitions and leaves the installation's files alone.

```powershell
.\scripts\tests\Test-GameplayPerformance.ps1 -ValidateOnly
.\scripts\tests\Test-GameplayPerformance.ps1 `
    -WorkspaceRoot 'D:\work\larp-updater-source-custom' `
    -InstallRoot 'D:\path\to\Larp' `
    -Executable 'D:\path\to\candidate\larp.exe' `
    -ShaderPack 'D:\path\to\candidate\shader-replace'
```

Use the same machine, driver, display and starting save for comparisons. To seed the shader and pipeline caches, copy a compatible `cache` directory into a disposable `fixture-*` folder directly below the workspace's sibling `larp-gameplay-fixtures` directory and pass the fixture path with `-Fixture`. LARP's source-tree guard requires the private game data and cache to be outside the workspace. The manifest can be invalidated by the build or a changed replacement shader path, including the copy into each run folder. Check the manifest outcome in each result before comparing startup. Keep one capture active at a time and keep the test game open and unminimized. The harness uses copied launcher settings and pins windowed SDR, DLSS Performance, a 60 FPS cap, and frame generation and DLSS 5 NR off. It disables detailed GPU timing and cache trimming for measurement. The normal driver can still manage its own cache.

The built-in `LARP_INPUT_SCRIPT` sends two **A** presses after the title accepts input. While the pipeline progress bar is visible at the top, the title holds input. The harness captures the warmup window and follows the input-release marker in `play.log`. Use the prepared save where continuing from the main screen starts the autonomous story sequence. Let it run without intervening. The first DLSS feature creation starts the clock. The harness monitors `play.log`, captures the game window every 30 seconds, and closes only its own process once it has five minutes and the final frame batch. Review the screenshot series for visible corruption and verify that it depicts the intended scenes. Ask the user to review ambiguous frames.

`LARP_LOG_FRAME_INTERVALS=1` logs chronological base-frame intervals alongside each existing five-second frame summary. It defaults off and is included in the existing runtime-only log prefix for cache matching. Keep it in benchmark runs and leave normal launchers at the default. If upstream provides equivalent per-frame telemetry, retire the local switch and use that telemetry.

To replay the source changes, apply the [input-unlock patch](../../patches/larpcity/larp/PR2702.patch) from [LarpCity PR #2702](https://github.com/larpcity/larp/pull/2702), [merged revision `6f1211db`](https://github.com/larpcity/larp/commit/6f1211dbc32d6c98fb10cb850aa5bf2ff650b7e2), on the recorded source base. Apply the [frame timing patch](../../patches/standalone/CNF-Larp-Custom/compat-automated-gameplay/compat-automated-gameplay.patch) next. Use the checkout's version of the launcher harness with that executable.

The score uses time from +5 through +300 seconds after DLSS initialization. It records world-entry gaps separately in the first five seconds. Typical FPS is the reciprocal of the median frame time. The 1% and 0.1% lows are reciprocals of the mean of the slowest `ceil(N × fraction)` frame times. The typical goal requires at least 90% of intervals within 54–60 FPS. The low targets also limit the fractions of frames slower than 40 and 30 FPS to 1% and 0.1%. Score unrounded samples and require at least 1,000 intervals. A missed target, a gameplay error, absent screenshots, or incomplete coverage exits nonzero. Review and record the visual verdict before calling a run validated.

Each run saves `result.json`, `frame-times.csv` and its logs under `build/larp-traces/<run-id>`. Screenshots go under `build/screenshots/<run-id>` and are exempt from cleanup. Keep the small evidence files. Remove disposable fixture copies and experiment build intermediates when finished. Verify the drive remains above 700 GiB free before staging or starting a run. Never clean the installed game, its cache, or the screenshot archive as part of this workflow.
