# 1.3.1-2-dev

See [validation and incremental replay](docs/Validation.md) for fast local checks, isolated hardware tests and release requirements.

For the [main-based performance stack](docs/Performance.md), run `./Build.ps1 -Series RecorderDilihPerformance -SourceOnly -Output build/performance`. Omit `-SourceOnly` to compile into a fresh output folder. The historical `Baseline` series remains separate.

The main-based preview uses `./Build.ps1 -Series RecorderDilihPreview -Output build/preview`.
The private preview stages the compiled shader set in `bin/shader-replace` beside `bin/larp.exe`. Keep the two together. Staging checks shader names against the build inventory, verifies sidecars against their source files and rejects unrelated files before copying.
Keep the preview `bin/licenses/fontdue` and `bin/licenses/libdeflate` notices with the executable.
Its executable includes [offline precompile](docs/Dilih.md#offline-precompile).
Fresh DILIH preview and performance packages ship [user.env](configuration/user.env) with `LARP_CHUNKS=0` and `LARP_WARM=all`. The performance executable uses both defaults even with an empty `user.env`. The optional offline hook also treats an unset `LARP_WARM` as `all` and waits for command-line preparation before starting the game. Keep your existing graphics settings when updating. The two settings select the full known catalog at startup, with normal memory limits.
See [private DILIH 1.4.1 tables and the optional pre-launch check](docs/Dilih.md#private-startup-data) for `-DilihTablesZip` and the Windows launcher hook. The tables and third-party runtime DLLs stay outside Git.
For [recorder comparisons](docs/Recorder.md#recorder-first-replay), warm the preview once and keep the pipeline path fixed. Capture paths can vary.

## Earlier 1.3.1-1-dev recipe

This branch contains the build recipe for the Series X comparison. It starts at
[LarpCity v1.3.1](https://github.com/larpcity/larp/tree/01a5913403c77f5f86823079791e963f92998daf)
and follows [DILIH v1.4](https://github.com/RicerBoy/DropItLikeItsHot/tree/c5f92c0f9d79d53ee811366598148e6f41538a87)
on all runtime differences, including deletions. Agent instructions, repository
hooks and GitHub administration are excluded from the overlay.

## Build

Install Git for Windows (tested with 2.56.1), PowerShell 7.4 or newer, Node.js
24, Rustup with the 1.98.1 MSVC toolchain, Visual Studio C++ x64 build tools
and the Windows SDK. Use a short path with enough space for a release build.
On D the script requires 730 GiB free for the local benchmark reserve.

```powershell
git clone --single-branch --branch 1.3.1-1-dev https://github.com/fsamareanu/CNF-Larp-Custom.git perf131
Set-Location perf131
pwsh -NoProfile -File ./Build.ps1
```

Each run uses a new directory. Pass `-Output ./another-build` to repeat.
`-SourceOnly` stops after replay. `-Test` adds the locked release workspace tests.
The default run fetches both tags and downloads the two release ZIPs. To use
local copies supply `-LarpZip` and `-DilihZip`. Both archives must match the
SHA-256 values in [the lock file](configuration/stack.json). Network access
to the source repositories and Cargo dependencies is still needed.

The eight ordinary Git patches are checked into [patches/DILIH](patches/DILIH). The builder verifies
their SHA-256, checks applicability and runs `git apply --index` in order.
It never generates a diff to apply during the build. For excluded files (including
shader deletions, title-specific code, packaging, licenses and vendor content),
`external` lists exact path hashes and the action per stage. Git restores only
those paths from the locked donor or removes them when absent there. The
original unfiltered diff hashes are recorded for provenance. Each intermediate
tree is verified. The final staged tree must be
`17ed4c1d53f6e6154d10b5fa9620f57eafe24336`. Check it with
`git -C build/source write-tree`. HEAD remains at the base commit. A clean
Git diff against the donor outside the three exclusions is mandatory.
The check covers the source content. PE timestamps, debug paths and linker
versions can affect the executable hash. Keep the two upstream sources and
archives available privately for disaster recovery. This branch contains no
third-party payloads, local saves or proprietary shader sources.

## Runtime

The output is `build/runtime/bin/larp.exe`. The normal x64 build uses the
donor release profile. Only the locally compiled program goes into the runtime.
The packaging script verifies 134 DXIL programs and 69 sidecars from the
official 1.4 package. It adds the one missing default-heap water compute shader from v1.3.1, giving
135 compiled shaders plus 69 sidecars. Overlaps retain DILIH's version.
It reads three checksum-identified compressed blocks
from the verified release locally and writes five data files through the
supported pipeline cache layout. Keep those five files when refreshing the
cache, or rebuild the package. The release names a different private build
commit, so the public source and the vendor binary have separate identities.

Use `runtime/configure.cmd` to choose your own local folder, then
`runtime/series-x.cmd`. The stock 1.3.1 launcher and options are included.
The benchmark profile uses 4K DLSS Performance M, SDR, Reflex on, FG off,
high soft shadows and the donor's default smooth pacing and exposure.
Settings left at default are omitted. No pre-warmed caches, profile changes,
game files or saved progress are supplied. The build never starts the game.

For a disposable test fixture only, run
`./scripts/Enable-Input.ps1 -Runtime ./build/runtime` before launch to generate
the unattended input sequence. The helper appends its absolute path to
`user.env`. Run it after placing the fixture in its final location.
Keep all `LARP_*` overrides in `user.env` beside `options.ini`, one
`NAME=value` per line. Leave the shipped launcher unchanged.
The input sequence can advance menus and should stay out of
a live installation. No machine-specific driver profile is selected.

Keep generated source, extracted files, local patches, tables and binaries
private. Follow each upstream license and asset policy. The output manifest
in `build/SHA256SUMS.txt` describes the package before configuring or running it.

## Shader source inspection

From a Visual Studio x64 developer PowerShell with the Windows SDK tools
on PATH, run the following after building.

```powershell
pwsh -NoProfile -File scripts/Export-Variants.ps1 -Runtime ./build/runtime -Output ./variants
```

The local `variants/source` directory contains 49 textual DXIL assembly files.
These can be reassembled with the included C++ source and the Windows SDK.
They retain the compiled instructions and bindings. The original high-level
HLSL, comments and variable names cannot be recovered exactly. The checker
validates each new container and compares the disassembled text, allowing
only a different shader hash comment. It never replaces runtime shaders.
Keep the local dumps and verification outputs outside Git under the
[donor's asset rules](https://github.com/RicerBoy/DropItLikeItsHot/blob/v1.4/docs/asset-policy.md).
No binary payloads are committed.

## Attribution

The patch series is derived from the two revisions linked above, under
GPL-3.0-or-later. Credit to CNF, the LarpCity contributors, RicerBoy and
DropItLikeItsHot contributors, Marvisak and the VIctory contributors.
See [upstream credits](https://github.com/RicerBoy/DropItLikeItsHot/blob/v1.4/CREDITS.md)
and the license notices preserved by the build.
## Optional flight recorder

[Pipeline lead times](docs/Recorder.md#pipeline-lead-times) · Include shaders in LARP_RECORDER_FEATURES in private user.env or select all with the lead patch. Open Pipeline first use in the frame report.

[Transitions](docs/Recorder.md#transition-timeline) · Use "presentation" or "all" in LARP_RECORDER_FEATURES in private user.env with the view patch. Pass the matched play.log to the inspector for director and control changes.

[Stationary title workers](docs/Recorder.md#stationary-title-workers-on-recordermain) · Enable `cpu,quiet,wakes,scheduler,runnable` or `all` with the RecorderMain quiettitle patch to inspect the last observed sender state.

[Recorder branch](https://github.com/fsamareanu/CNF-Larp-Custom/tree/recorder) · [Rebuild and verify diagnostics](docs/Recorder.md#recover-the-diagnostic-build)

On the main preview, `submitlock` reports acquisition time on both submission paths. See the [recorder guide](docs/Recorder.md) for timing boundaries.

Choose a fresh output directory per series. The private series leave the installation alone. Use PowerShell 7.4 or later.

| Build.ps1 -Series | Source order | Details |
|---|---|---|
| Recorder | [main cc19ff3](https://github.com/larpcity/larp/tree/cc19ff33895831cb36d55e4f6ad0d1db10a66774) → recorder | [Recorder, inspector and tests](docs/Recorder.md). No DILIH fetch. |
| RecorderMain | LarpCity 01d42d5 + recorder and CPU sampler only | [Replay and timing boundaries](docs/Recorder.md#recorder-on-larpcity-01d42d5) |
| RecorderSampler | Recorder → optional CPU sampler and adapter | [Sampler attribution](docs/Recorder.md#recorder-first-replay) |
| RecorderDilih | Historical v1.3.1 recorder with sampler → DILIH 1.4 → host probes without the reserve | [DILIH replay](docs/Dilih.md) |
| Baseline | RecorderDilih → selected performance patches through partial #1780 | [Performance replay](docs/Performance.md) |
| Dilih (default) | v1.3.1 → DILIH only | Original packaging path, no recorder |

```powershell
$out = Join-Path $PWD 'build/recorder'
./Build.ps1 -Series Recorder -SourceOnly -Output $out
./scripts/Test-Recorder.ps1 -Output $out
./scripts/Compile.ps1 -Source "$out/source" -Output $out
& "$out/bin/recorder/recorder-inspect.exe" --help
```

Both standalone series use the [main adapter](patches/recorder/first/compat-main/01-recorder.patch) and exclude the mip reserve. Combined series still reproduce the historical build during the rebase.

Raw recording is off by default. In the private package's `user.env`, set `LARP_HANDOFF_CAPTURE=./capture/raw/handoff.csv`. The CSV filename is a template. The recorder inserts a unique run folder every time. By default, reports go to `capture/reports/run-<epoch-ms>-<pid>-<sequence>/` under the package root. To change just the report root, set `LARP_RECORDER_REPORT_DIR=./my-reports` in the same file or pass `--output-dir DIR` to the inspector. [Output paths and precedence](docs/Recorder.md#output-paths).

Each inspector run writes **report.json** and **analysis-prompt.md** next to index.html. Give the JSON and prompt to an agent for analysis. No upload or model call is performed. [Fields, missing values and validation](docs/Recorder.md#machine-analysis).

### Standalone development

The [standalone Windows x64 Rust crate](crates/larp-recorder/) contains the writer, bounded producer buffers, selector parser, CPU sampler and capture-directory allocator. You can run its tests without compiling LARP, loading a save or registering a GPU profile.

```powershell
cargo test --locked --manifest-path crates/Cargo.toml -p larp-recorder
```

`Apply-Recorder.ps1` applies [one recorder patch](patches/recorder/compat-standalone/integration.patch) directly after the LarpCity and DILIH layers. The separate reserve implementation restores the historical tree before the remaining [production patches](patches/prod) follow it in the [documented order](docs/Performance.md). The [production manifest](configuration/production.json) identifies each source revision and checksums. Add `-Baseline` for the selected private stack through partial #1780 (modular tree `f51a79d9539a2f003d18ab2eedf9e9397ed6aaa3`). To reproduce the **exact pre-extraction source** of the recorder-off comparison, use `-Baseline -LegacyRecorder` (tree `692379004740509b92e091519c4b6d7e8178ac2d`). The standard build without this script has no recorder dependency. Leaving `LARP_HANDOFF_CAPTURE` unset disables collection in private builds. A disabled private binary still contains the probes.

See the [recorder manual](docs/Recorder.md) for setup, event fields, examples and how to interpret the longest wait. For wait attribution, put `LARP_RECORDER_FEATURES=wakes,submission,memory,presentation` in the private package’s `user.env` beside `options.ini` with the capture path and duration below.

For historical experiments that start from the donor overlay, the following compatibility entry point remains available. Use a different fresh output directory.

```powershell
$out = Join-Path $PWD 'build/legacy-order'
./Build.ps1 -Output $out -SourceOnly
./scripts/Apply-Recorder.ps1 -Source "$out/source"
./scripts/Compile.ps1 -Source "$out/source" -Output $out
& "$out/bin/recorder/recorder-inspect.exe" --help
```

For the private 64 KiB object upload experiment, append `-FreshObjectUploads` to the **Apply-Recorder.ps1** invocation above on a fresh source tree. Omit it for the matched control. The standard build and the recorder alone retain their existing behavior. The experiment prepares up to 48 MiB of single-use resources for direct object uploads on native Windows NVIDIA systems with GPU upload heaps and at least 12 GiB of reported memory budget. See the [counter instructions](docs/Recorder.md#fresh-object-upload-experiment).

To compare ray-tracing table construction on a fresh private tree, use `-RayTracingTables` for the candidate and `-FirstSweepUploads` for the control. The candidate includes the first-sweep experiment and applies the adaptations of [#768](https://github.com/larpcity/larp/pull/768) and [#6124](https://github.com/larpcity/larp/pull/6124), in order. It builds the persistent arrays directly and holds each shared backing buffer once. Per-structure ranges remain separate. No new runtime settings or shader cache changes are required.

### Private mip read experiment

On fresh private source trees use one of these options with `scripts/Apply-Recorder.ps1`. Each includes the preceding stack. The regular build and recorder without these options are unchanged.

| Option | Behavior |
|---|---|
| `-RayTracingTables` | Matched control with the existing upload and table experiments. |
| `-MipLock` | Adapt only the mip portion of [LarpCity #6276](https://github.com/larpcity/larp/pull/6276). Allocate and zero before acquiring the mip lock. Keep the lock timer immediately before acquisition. Ownership, publication and GPU slab handling stay unchanged. |
| `-MipReserve` | Include the lock change and enable the existing background pool of zeroed CPU read buffers by default in this experiment only. |
| `-RampSnapshot` | Include `-MipReserve` and retain eligible immutable level-zero RGBA8 pixels for the CPU colour-ramp reader after GPU submission. |
| `-ComputePriming` | Include `-RampSnapshot` and prime unrequested compute pipelines on discrete NVIDIA GPUs before world entry. |
| `-Baseline` | Include `-ComputePriming` and the tested subset of [#1780](https://github.com/larpcity/larp/pull/1780). |

The selected baseline adds coalesced BVH reads with short refusal paths, geometry capacity reservation, in-place prebuild sizing and sorted scratch lookup. The [original patch](patches/prod/larpcity-1780/b444b4c174536a71ea990d7f39eac0a00da49c5c/pr-1780.patch) is archival. The [bridge](patches/prod/larpcity-1780/b444b4c174536a71ea990d7f39eac0a00da49c5c/compat-pr-1780/preparation.patch) preserves descriptor revalidation, compaction flags and position-fetch reporting. No new settings or shader changes. One recorder-off comparison measured 13 versus 10 frames over 35 ms and 3 versus 1 over 50 ms. Worst frame time rose from 56.72 to 56.96 ms. This is a selected baseline, pending reversed-order confirmation.

Use `-Baseline` for new private comparisons. The worker binds the compute pipeline on its own command list and closes it without submitting it. Normal recording still binds the pipeline. No new runtime settings are needed. Use `-RampSnapshot` to isolate the effect of priming. The first comparison showed fewer slow compute binds but more gameplay frames over 35 ms. Track both in follow-up runs.

**Previous private comparison (2026-12-14).** The `-ComputePriming` source tree is `c5c3a495702bd719c5f7c06a540d9db63ff90b25`. Keep the #768/#6124 ray-tracing tables, #6276 mip allocation with the 96 MiB reserve, and the colour-ramp snapshot together. Both this baseline and its matched control include the upload changes and compute priming. Neither includes graphics priming. The control tree `8b3d750308cbb78e89cc6ffbc44ad23cc5c190aa` is reproducible by applying `patches/prod/dd431ad02ffd992807f3553d381924a4c725132a/compute-priming.patch` directly after `-FirstSweepUploads`.

One warm pair, control first, measured base frames from 3 to 140 seconds at 3840×2160 with DLSS Performance M and frame generation off. The baseline reduced frames over 50 ms from 7 to 1, frames over 40 ms from 13 to 9 and total excess time beyond 35 ms from 197.630 to 114.559 ms. Frames over 35 ms rose from 18 to 19. The 1% and 0.1% lows rose from 29.46 and 18.73 FPS to 30.53 and 21.46 FPS. In the reversed pair, the baseline ran first.

Across both warm pairs, the control and baseline respectively recorded 37 and 35 frames over 35 ms, 22 and 17 over 40 ms, and 10 and 4 over 50 ms. Total excess time above 35 ms fell from 342.992 to 297.028 ms. The reversed baseline had a 114.723 ms frame. Neither control had a frame over 100 ms. The 5.4% reduction in frames over 35 ms fell short of 10% and varied by run order. Keep this as the selected comparison baseline without claiming a confirmed pacing improvement.

Compare `-RampSnapshot` against `-MipReserve` with identical settings and independent copies of the warm seed. The private experiment detiles single-slice, 2D RGBA8 candidates at placement, up to 1 MiB per image and 32 MiB of retained pixel reservations. It discards the snapshot when a resource object can change the texture. Other readers and misses keep the normal readback path. Check placement overhead, CPU memory and visual output as well as the frame tail. No new runtime setting or shader cache change is required.

The pool has a 96 MiB ceiling including loans. It serves 128–704 KiB requests using 192, 384 and 704 KiB slots. Busy or empty bins fall back to ordinary allocation. The worker trims idle storage after five seconds without demand or when available physical RAM falls below 2 GiB. For the paired run leave `LARP_MIP_READ_RESERVE` unset in both fixtures. To explicitly disable the pool in a private candidate, put `LARP_MIP_READ_RESERVE=0` in `user.env` beside `options.ini`. No shader cache keys change.

Use the same `memory,locks,submission,presentation,wakes` recorder features on both arms. Match `ready` to `mip` by allocation ID. Compare total allocation time, title waits and frame intervals across the same route. The allocation moves outside the lock, so a smaller lock total alone cannot demonstrate faster frames. The archived PR patch is reference material only. Replay the adapted patch under `compat-pr-6276` rather than applying the full PR.

For a matched startup comparison, use **-FirstSweepUploads** instead of **-FreshObjectUploads** on a fresh recorder tree. It includes the 48 MiB reserve and prepares up to 64 MiB more for the first full descriptor sweep. The worker never refills that extra storage after the sweep starts. Both experiments use the same counters and require no additional runtime settings.

The diagnostic compile stages `bin/larp.exe` and `bin/recorder/recorder-inspect.exe` under the output directory. For main-based builds the script checks the shader inventory, heap variants and sidecars and verifies the staged files by SHA-256. Use the whole bin layout in a private fixture. Keep the regular build and live installation separate. Source patches stay in the repository. Put the following in the fixture’s user.env beside options.ini. The shipped launcher sets the package root as its working directory. Leave the same relative template in place across launches. The recorder creates the parent and reserves a unique run directory before starting either producer.

```text
LARP_HANDOFF_CAPTURE=./capture/raw/handoff.csv
LARP_RECORDER_FEATURES=all
LARP_HANDOFF_SECONDS=146
```

The recorder runs only with a nonempty capture path. It creates a new CSV, buffers up to 262,144 queued events, and writes a completion row. The first 128 producer threads each have 1,024 slots. Busy or full buffers and additional threads use the shared 131,072 slots. The writer swaps batches before formatting. Use timestamps to order rows and check the completion row for drops. Keep all output private. Look for `Recorder capture folder:` in play.log. Each launch atomically reserves `capture/raw/run-<epoch-ms>-<pid>-<counter>/`. The CSV and cpu-clock.txt use exclusive creation in this directory. The recorder owns the profile destination while active. Standalone CPU sampling still honors LARP_CPU_SAMPLE_OUT. Check the log for the selected groups and allow at least one extra second for the writer to finish.

The default selection is all groups. To limit collection, replace the features line in the isolated user.env with one of these examples.

```text
LARP_RECORDER_FEATURES=submission,locks,descriptors
```

```text
LARP_RECORDER_FEATURES=cpu,scheduler,gpu,presentation
```

```text
LARP_RECORDER_FEATURES=wakes,submission,memory,presentation
```

Names are case insensitive. Spaces and duplicates are allowed. Use all or none alone. An unknown group or empty list element disables the recorder with a warning. Present and return markers remain for every nonempty selection. Independent profiling switches can still enable their own logs. CPU samples require the cpu group with a capture path. The scheduler group adds per-sample work counters when combined with cpu. The wakes group timestamps successful signals at call entry and records their duration and caller. The HTML report uses handle and time overlap within the frame to identify candidates. A handle match cannot establish causality. Native calls outside the imported functions and signals before the frame may be absent.

| Group | Observations |
| --- | --- |
| cpu | Sampled thread ID, module offset and up to four caller offsets. Default 250 Hz. The inspector separates samples without usable offsets from repeated locations. |
| scheduler | Observed waits of at least 100 µs, fence event requests, sets, sleeps and sampled thread work |
| wakes | Single-object waits of at least 100 µs, caller offsets, timeout, alertability, result, fence requests and sets, and successful title imports of SetEvent, ReleaseSemaphore and ReleaseMutex. Included in all. Works without scheduler. |
| locks | Submission acquisition, mip ownership spans of at least 10 µs and descriptor pass wait and hold times |
| submission | Queue tickets, drains, batch size, list count, residence and exclusive worker stage totals in ns. The offline report shows measured and uncovered time per batch in ms. |
| gpu | Title fence values, relay waits and raw GPU tick ranges on landed lists via card timing |
| `recycle` | List reuse, recycling, allocator resets and pool acquisition times. |
| `rtprep` | In the isolated user.env beside options.ini use `LARP_RECORDER_FEATURES=presentation,rtprep,rtbuild` with a capture path or keep `all`. Check play.log and handoff.csv for preparation and per-part refresh in CPU ns. [RecorderMain timing boundaries](docs/Recorder.md#recorder-on-larpcity-01d42d5). |
| `packedreads` | Packed index header and block reads, including kernel fallback counts, failures, totals and peaks. |
| `mutexes` | Contested acquisition time, hold duration and overlapping owners for instrumented locks. |
| `runnable` | Ready thread observations and scheduling delay bounds. |
| `rtbuild` | CPU time before and inside ray-tracing builds, slowest call and title list. |
| `psouse` | Prior and overlapping calls on a host pipeline wrapper for SetPipelineState calls ≥100 µs. |
| `quiet` | With `cpu`, sample recently active workers once after 12 ms without observed cycle progress. |
| `dispatchsample` | In the private user.env, select `LARP_RECORDER_FEATURES=presentation,dispatchsample` or keep `all`. Compare per-worker compute binding and direct dispatch medians in index.html and report.json (compute_samples). |
| `bindphases` | Includes pipeline call timing and the longest contiguous section of each slow bind. Included in all. |
| `pipelinebind` | Slow binds with SetPipelineState duration in µs. For RecorderMain add bindphases and psouse to distinguish first-bind admission from the driver call |
| `listlinks` | Submission timing plus FIFO ticket, command-list identity and slot, included in all |
| recording | List reset and close, recording thread draw and dispatch totals, binds of at least 100 µs |
| memory | Mip allocations, reuse and retirement plus [available RAM, commit headroom and physical load](docs/Recorder.md#memory-samples) linked from slow frames in HTML and JSON |
| descriptors | Heap changes, selection, resolution, publication and pass substeps |
| shaders | Cache-key hashes, driver creation and RecorderMain first-use waits. With a capture path in private user.env beside options.ini, select `LARP_RECORDER_FEATURES=presentation,shaders,wakes` or keep `all`. Verify play.log and [pipeline wait rows](docs/Recorder.md#pipeline-first-use). |
| storage | Lane and sequence, queue delay, request sizes, reads, unpacking and landing. A delay of u64::MAX indicates missing enqueue timing. |
| presentation | Host entry, DXGI, Reflex, cap waits and the [longest named title call](docs/Recorder.md#read-the-longest-handle-wait). Include `wakes,cpu` for nested senders, repeated locations and the last sampled caller before each signal. |

### RecorderMain capture triggers

In the private package's `user.env` beside `options.ini`, use one entry per key.
For a capture independent of the upscaler, use the loading-screen event.

```ini
LARP_HANDOFF_CAPTURE=./capture/raw/handoff.csv
LARP_RECORDER_TRIGGER=gameplay
LARP_HANDOFF_SECONDS=15
```

Choose `present` for the first successful Present return, `manual` to create
the empty `start` file at the path printed in play.log, or `hitch` for the
first interval at least `LARP_RECORDER_HITCH_MS=35` ms (integer 1–5000).
Omitting the trigger preserves `dlss` for existing comparisons.
Keep `trigger.txt` beside the CSV in its unique run directory for HTML and
JSON inspection. See [trigger timing and limits](docs/Recorder.md#recordermain-capture-triggers).

Use LARP_HANDOFF_DELAY_MS for an optional delay up to 3,600,000 ms from the selected event (first successful Present for hitch). LARP_HANDOFF_SECONDS accepts 1–600 seconds and defaults to 15. The CSV clock starts at the requested window. For a full route use 146 seconds with no delay. The experimental LARP_MIP_READ_RESERVE remains off by default.

### Trace a bind and its submission in one pass

Use a private recorder build. In `user.env` beside `options.ini`, replace duplicate entries and keep each value on its own line. This example captures the 20 seconds starting 113 seconds after the first DLSS initialization. The optional timestamped log and frame intervals support the unattended scorer.

For matched timing on the main preview, set LARP_LOG_FRAME_INTERVALS=1 in the fixture user.env on both sides. The meter logs base present intervals in microseconds in presentation order before sorting each report. Count values strictly above 35000 for the 35 ms threshold. Exclude incomplete windows after the last report. For an upstream control, apply only patches/recorder/first/compat-main/04-frame-intervals.patch and use the normal info log. The minimal filter in this example requires the DILIH logging changes.

```text
LARP_LOG=minimal
LARP_LOG_FRAME_INTERVALS=1
LARP_HANDOFF_CAPTURE=./capture/raw/handoff.csv
LARP_HANDOFF_DELAY_MS=113000
LARP_HANDOFF_SECONDS=20
LARP_RECORDER_FEATURES=wakes,submission,recording,pipelinebind,bindphases,listlinks,presentation
```

Remove the capture path to stop recording. With a capture path, a blank or missing selector enables all groups. Check `play.log` for the chosen groups and unique capture directory. From the package root run `bin\recorder\recorder-inspect.exe logs\play.log --skip-ms 0 --end-ms 20000`. Times in the report start at the delayed capture. Confirm zero drops and open `index.html` in Edge. Keep the generated frame pages, `objects.html` and any `handoff.html` beside it. Use Back to return from the linked explanations. Raw captures and generated reports stay private.

### Inspect a capture in Rust

For automatic slowdown explanations, use `LARP_RECORDER_FEATURES=wakes,submission,memory,presentation` in the private package’s `user.env` beside `options.ini`. Open **What slowed this frame?** in the HTML report. The Rust tool compares exclusive time with a nearby frame and follows candidate signals one worker further. Existing captures with these groups can be reanalyzed offline. See [how to interpret the comparison](docs/Recorder.md#automatic-slowdown-explanations).

With `wakes` selected, the HTML report compares the worst frame’s uniquely matched title signal with frames up to and over 35 ms. Check the median matched wait in each group before treating a common handoff as a cause. Detailed signal tracing can substantially increase CSV size.

To compare compute bursts with waits, set `LARP_RECORDER_FEATURES=wakes,recording,presentation` in the private fixture’s `user.env` beside `options.ini`, or use `all`. The worker handoff table shows the largest complete sender batch by command count, its elapsed time and the part overlapping the wait. See the [manual](docs/Recorder.md) for boundaries and limitations.

Open **Worker handoff** in `index.html` or the standalone `handoff.html` for the worst frame (or the one selected with `--frame`). It appears for intervals over 35 ms with recorded waits of at least 1 ms on the same Present thread. The Rust inspector uses the existing `wakes` data without new runtime settings. Read indented waits as overlapping time. A short release-to-return gap in microseconds points to work before the release. A match alone cannot prove a race.

Run from the private package root after the log merges. With no path argument the tool finds logs/play.log relative to its own executable and reads the last recorder folder line. For an archived run pass the CSV, directory or matching play.log. Relative input paths resolve from the current working directory.

```bat
bin\recorder\recorder-inspect.exe --end-ms 140000
bin\recorder\recorder-inspect.exe logs\play.log --end-ms 140000 --frame 18959
```

Replace the example frame ID with one in the first report. Each invocation creates a fresh report in the configured report root, defaulting to `capture/reports/`. Open **index.html** in Microsoft Edge. It works offline without JavaScript. Select a graph marker or table link to see the Present thread, comparable healthy frame, wait handle and overlapping workers. Expand the evidence panel for queue tickets, preparation stages, allocation sizes and sampled callers. Start with the longest measured span. A worker active at the same time is a lead. Confirm dependencies before changing it.

- **Host before DXGI** locates time inside host presentation outside nested timers. The longest API call can overlap those phases. Do not add it to the frame duration.
- **frames.csv** covers complete intervals between Present returns. **spikes.csv** filters intervals strictly over 35 ms. These intervals can differ slightly from base-frame logging. Use the latter for scoring.
- **--frame** also writes **context.csv** with raw events up to five seconds before and after that frame, clipped to available data. This excerpt has no completion footer and cannot be scored as a complete recording.
- The default window excludes the first three seconds and keeps the rest. Use **--skip-ms 0** for startup or a delayed window. Use **--end-ms 140000** for the short route. Reports distinguish observed waits from unexplained time. Missing groups, absent signals and work crossing interval boundaries can limit attribution.

The inspector uses only the Rust standard library and embeds scripts/recorder_header.html at compile time. To rebuild the inspector independently from the repository root, substitute the private package location for build/fixture. The target bin/recorder directory must exist.

```bat
rustc --edition 2024 -O scripts/recorder_inspect.rs -o build/fixture/bin/recorder/recorder-inspect.exe
rustc --edition 2024 --test scripts/recorder_inspect.rs -o build/fixture/bin/recorder/recorder-tests.exe
build\fixture\bin\recorder\recorder-tests.exe
```

### Optional legacy analysis and synthetic replay

The earlier Node.js reports below provide the JSON export and replay input. Use a separate copy for each invocation because these older tools reuse fixed output names.

```powershell
$package = (Resolve-Path ./build/fixture).Path  # Adjust to your isolated package.
$entry = Select-String -LiteralPath (Join-Path $package 'logs/play.log') -SimpleMatch 'Recorder capture folder: ' | Select-Object -Last 1
if (!$entry) { throw 'No recorder folder in this log' }
$dir = ($entry.Line -split 'Recorder capture folder: ', 2)[1].Trim()
node scripts/Recorder-Report.cjs test
node scripts/Recorder-Report.cjs (Join-Path $dir 'handoff.csv')
```

Read recorder-report.json beside the CSV. It examines complete return intervals from 3 to 140 seconds of the recorded window. The report marks intervals over 35 ms, pairs over 90 ms and runs of at least three frames over 25 ms. It merges overlapping five-second context ranges. Check firstUs and lastUs for clipped context. It ranks positive differences in title-thread spans against a nearby frame at or below 25 ms with similar list, draw and dispatch counts when available. Missing groups limit matching. Other workers may overlap. A nearby signal is a candidate wake, and GPU ticks are reported at readback. Only kernel tracing can establish precise scheduling or paging causes. Use base-frame logs for scoring.

When eligible, spike-mips.dat models the slow frame with the most mip allocation time and five seconds of context on each side. Use it in place of mip-workload.dat with the CPU replay below. Keep the raw CSV for full event detail. Failed or incomplete exports cannot be scored.

For the legacy 15-second early capture use the following command.

```powershell
node scripts/Analyze-Handoff.cjs $dir
```

The analyzer checks the 3–14.5 second interval and prints the longest frame ending at 8.25–8.50 seconds for the recurring early hitch. Inspect the JSON for other frames. Times are microseconds. Thread cycles indicate work, not elapsed time. Overlapping waits and calls are counted once. Unexplained time may include uninstrumented work or descheduling. Recording spans inferred from same-thread resets and closes and fence correlations are clues, not proof of causality. This is a diagnostic sample, separate from performance scoring.

### Correlating sampled work and allocation bursts

Use the optional recorder above. For CPU samples, add the following overrides only to the isolated profile. Sampling starts automatically at the capture window unless an external LARP_CPU_SAMPLE_START trigger is configured. For allocation timing alone use LARP_RECORDER_FEATURES=memory,locks and omit the sampler overrides.

```text
LARP_CPU_SAMPLE=500
LARP_CPU_SAMPLE_SECONDS=16
```

Run the following in order from the repository root. Use a new output directory for each run. Keep profiles, derived workloads and measurements private.

```powershell
# Use $dir from the log lookup above.
node scripts/Analyze-Handoff.cjs $dir
node scripts/Join-Worker.cjs $dir
node scripts/Make-MipCase.cjs $dir
rustc --edition 2024 -O scripts/replay_mips.rs -o "$dir/replay_mips.exe"
foreach ($budget in 0,96,96,0) {
    & "$dir/replay_mips.exe" "$dir/mip-workload.dat" $budget
}
```

Join-Worker identifies the most frequent recording thread resetting a list within 500 microseconds of first submission. It requires over 80% coverage and skips ambiguous intervals. Inspect worker-spans.json for sample locations. A sample is timestamped after the sampled thread resumes. Treat this as approximate correlation. The mip events record request size, allocation duration, lock acquisition time and final retirement under a local sequence ID.

Make-MipCase targets the largest cumulative allocation time in a worker span starting 8.0–8.9 seconds after DLSS. It keeps five seconds on both sides plus allocations still live at the start. The CPU replay preserves allocation order and lifetimes without delays. The nonzero budget models ideal foreknowledge of the burst and pre-touches ready buffers. It does not model storage writes, GPU work, concurrent refill or game frame time. Compare against zero budget and charge preparation separately. Columns are budget MiB, stock bytes, preparation microseconds, requests, hits, target allocation nanoseconds and worst request nanoseconds. The replay rejects over 1 GiB in live allocations or over 128 MiB in ready stock.

### Follow recorded objects

Keep the complete analysis directory together. Open `index.html` in Edge and select a highlighted frame. Click a thread, handle, call site, command list or submission ticket to open its activity in that frame in `frame-<number>.html`. Choose a linked activity such as `wait` to see its records on the selected thread. Use the explicit object guide for definitions. Open **Capture coverage** to see actual event counts and expand **Not observed** for missing channels. The inspector omits unavailable columns and empty evidence sections. A missing channel can mean an absent host hook, a disabled probe or no matching activity. Recorded zeroes remain visible. Use Back to follow a chain in reverse.

**Present thread timeline.** In the fixture’s `user.env` beside `options.ini`, keep the default `all` with capture enabled or use `LARP_RECORDER_FEATURES=submission,presentation` for the marker view. Verify event counts and drops. The inspector splits consecutive returns at the first same-thread Execute, Present, host and DXGI markers where available. It compares matching intervals with a nearby frame. Missing intermediate markers give broader intervals. Ambiguous boundaries or a thread change suppress the timeline. Execute spacing includes all intervening work. These elapsed milliseconds locate a delay but cannot establish its cause.

`report.json` stores the same intervals in `elapsed_phases_us` with `peer_id` and signed frame-minus-peer deltas in microseconds. Missing comparisons are null. Keep these separate from `title_us`. The legacy `largest_span` field ranks exclusive category totals, and `unknown` sums all unclassified time, potentially across multiple gaps.

**Wait coverage on the rebased source.** The final recorder timing patch observes imported single-object waits and Sleep calls lasting at least 100 µs. In the same private `user.env`, leave `LARP_RECORDER_FEATURES=all` with capture enabled or select `LARP_RECORDER_FEATURES=scheduler,wakes,submission,presentation,cpu,quiet`. The default remains off without a capture path. `scheduler` enables waits and Sleep, `wakes` adds wait sites and successful event, semaphore and mutex releases, and `submission` includes FIFO timing where the worker exists. Selecting `wakes` alone also enables waits. No spin or profiling option is required. Logging can affect timing, especially for frequent signals.

Open a frame in Edge and check **Timing probes enabled** and the dropped count. Each timeline row shows the exclusive calls clipped to its boundaries, the remaining elapsed time and available thread cycle differences. The longest Execute spacing overlaps the first Execute to Present interval. Quiet samples identify lack of observed cycle progress. Cycles cannot be converted to wait durations. Missing instrumentation, short calls, native waits outside the imported functions and scheduler delays can leave gaps. A signal candidate does not establish a wake dependency.

**Quiet sample names on Windows.** Keep `cpu-clock.txt` beside `handoff.csv` from the same run. With the optional sampler and `cpu,quiet` selected, the inspector checks named system modules against the Windows system directory. It reads local PE data without loading DLLs. It shows a function only when the DLL name, COFF timestamp, image size and exact export RVA match. Aliases share an address. Missing metadata, different versions, forwarded exports and inexact addresses retain numeric locations. In `report.json`, `quiet_samples` records the observed thread, offset in microseconds, module index, RVA and nullable export. A snapshot identifies the location at one instant. It cannot establish wait duration, handle or sender.

The timeline uses milliseconds from the preceding Present return. Select the longest bind to jump to the corresponding event. Reset and close boundaries suggest which list was being recorded. The same address can be reused. A matching signal is a candidate wake, and a batch duration covers all its tickets. Missing observations are unknown. The inspector reads the saved CSV again offline and requires no additional runtime flags.

### Check submission timing coverage

For relay waits use `LARP_RECORDER_FEATURES=presentation,submission,gpu` in the private fixture’s `user.env` beside `options.ini`, or leave the selector at `all` with capture enabled. The report decodes [relay conditions](docs/Recorder.md#relay-conditions) from existing GPU rows, including older RecorderMain captures.

For RecorderMain, set the capture path and `LARP_RECORDER_FEATURES=presentation,submission` in private `user.env` beside `options.ini` or keep `all`. Check play.log for the selection and inspect [CPU submission slices](docs/Recorder.md#submission-slices) in each slow frame. The same selection separates mip copies, barriers, descriptor publication, pool work and buffer writes on current RecorderMain.

With `submission` selected in the existing `LARP_RECORDER_FEATURES` line in the private fixture’s `user.env` beside `options.ini` (also enabled by `all`), open a frame’s submission queue and expand the earlier batches. Verify zero drops. Compare the full worker run with the sum of its exclusive stage times. The report converts nanoseconds to milliseconds and shows the difference as time outside recorded stages. This can include descriptor preparation, waiting, scheduling or missing events. A large difference alone cannot distinguish them. Only overlap is clipped to the drain. Missing stage rows leave coverage unknown.

### Find the longest section of a slow bind

In the private package, add `bindphases` to the single `LARP_RECORDER_FEATURES` line in `user.env` beside `options.ini`. For example, use `LARP_RECORDER_FEATURES=wakes,submission,presentation,recording,listlinks,bindphases`. A blank selector or `all` includes it when capture is enabled. Check the selection and capture path in `play.log` and confirm zero drops. Select a frame and open a worker or its `bind` activity. A pipeline ID opens that pipeline’s observations within the frame. The ID is local to the process and can be reused.

This selector adds clock reads at section boundaries while capturing. Each bind lasting at least 100 µs gets one `bindpeak` row matched by thread and end timestamp. Fields a, b and c are the section number, elapsed microseconds and pipeline identity. In order from 0 through 10 the sections are initial setup, descriptor heaps, root signature, pipeline state, pipeline retention and depth bias, shader stage setup, descriptor tables and samplers, memory preparation, root constants, root views and acceleration structures, and unordered access views. The longest single section includes any descheduling. It can include SetPipelineState. Do not add it to the call or bind total. Missing or ambiguous matches show “No value recorded for this metric”. Omit `bindphases` from an explicit selector for lower overhead.

### Compute bursts

In the private fixture’s `user.env` beside `options.ini`, keep the existing capture path and use one selector line, for example `LARP_RECORDER_FEATURES=wakes,recording,presentation,dispatchsample`. The default `all` includes this group. Omit `dispatchsample` from an explicit list to turn it off. Verify the selector in `play.log` and open **Compute dispatch samples** in the Rust report’s `handoff.html`.

Each recording thread samples one in 61 compute binds and independently one in 61 dispatch issue blocks. The counters can be at different positions. A bind can fail before dispatch. The issue block includes group-base lookup, splitting and DirectX calls. The median times measure CPU wall time in nanoseconds, including clock overhead. The leading section is the most frequent longest contiguous section among sampled binds. These frame-wide observations may span multiple lists. Periodic workloads can bias the sample. Do not multiply by 61 to infer total time or interpret the timings as GPU execution.

### Slow descriptor mirrors

In the private fixture’s `user.env` beside `options.ini`, include `descriptors` in `LARP_RECORDER_FEATURES` (also included by default in `all`). For a focused trace use `LARP_RECORDER_FEATURES=descriptors,presentation,locks` with the recorder enabled. A timed descriptor pass reports its longest individual section if it lasts at least 1 ms. Look for `descriptor mirror peak` in `play.log` or `mirrorpeak` in the capture. Existing `LARP_LOG_SLOW_SUBMIT=1` with `LARP_LOG_PICK_TIMES=1` also enables pass timing outside the capture window.

The Rust report identifies the reporting thread, descriptor slot and section. The pass ticket is local to descriptor timing. The timestamp is when the pass reports after unlocking. The section duration includes scheduling delays and is nested in mirror time. Do not add it to the pass total or infer contention from elapsed time alone. No peak can mean the threshold was not reached or recording was inactive. CSV fields are ticket, section in the high 32 bits with slot in the low 32 bits, and elapsed nanoseconds.

## Workers with unchanged cycle counts

In the isolated Series X fixture, edit the single selector line in `user.env` beside `options.ini`. Keep the existing capture path, or use the following example.

```ini
LARP_HANDOFF_CAPTURE=./capture/raw/handoff.csv
LARP_RECORDER_FEATURES=cpu,quiet,wakes,scheduler
```

`quiet` requires `cpu`. Both are included in `all` when recording is enabled. Omit `quiet` from an explicit list to avoid the extra observations. The sampler checks unnamed workers started in the runtime image. After observed activity followed by at least 12 ms of unchanged cycle readings it attempts one snapshot, then waits for new activity. Capturing a context briefly suspends the worker and can change timing. Use the same selection in both comparison runs.

Verify the selector in the handoff selection line in `play.log`. In the Rust report open a slow frame and follow a worker link to its timeline. A `quiet` row contains the observed thread ID, module index and relative offset packed into the high and low 32 bits, and first runtime caller. `quietstack` carries the same ID, the next two caller offsets packed together and the final offset. The row writer is the sampler. Missing offsets are zero. A missing snapshot is inconclusive. These rows are excluded from CPU-work totals. A flat counter alone cannot distinguish a wait from an idle or unscheduled thread. Check overlapping wait and signal records before attributing a stall.

### Pipeline use history

In the private package, edit `user.env` beside `options.ini`. Keep the capture path and window settings above. Set one selector line, for example `LARP_RECORDER_FEATURES=psouse,bindphases,wakes,recording,listlinks,presentation`. The recorder stays off without a capture path. With a path, the default `all` includes `psouse`. Omit it from an explicit list to avoid the two atomic counter updates per pipeline change.

Verify `psouse` in the selection line in `play.log`. Open **Slow SetPipelineState calls** in the Rust HTML report. For each call lasting at least 100 µs, follow the worker and pipeline links to inspect activity in that frame. History includes fast calls and calls before the delayed window. A first call means the first instrumented draw or dispatch binding on that host wrapper. Shared native PSOs can have several wrappers. Overlap means an earlier call on that wrapper was still active at entry. Neither observation proves shader compilation or lock contention.

The `psouse` event carries call duration in µs, the prior count in the low 48 bits and active count in the high 16 bits of the second field, and the native pipeline address in the third field. Durations are nested within bind timing. Do not add them to the parent. Older captures have no use history.

## Ray-tracing recording time

In the private fixture, edit `user.env` beside `options.ini`. To capture slow CPU recording batches and their command lists, use one copy of each line.

```text
LARP_HANDOFF_CAPTURE=./capture/raw/handoff.csv
LARP_RECORDER_FEATURES=rtbuild,recording,listlinks,wakes,presentation
```

Recording is off without a capture path. With a path, the default selection and `all` include `rtbuild`. Omit it from an explicit selection to avoid its per-call clock reads. Verify the selection and unique capture path in `play.log`. Run `bin\recorder\recorder-inspect.exe logs\play.log` and open **Ray-tracing recording** on a slow frame. Follow the worker and title list links to see other activity on that frame.

The report includes batches taking at least 0.1 ms, attributed to the frame in which recording finished. Compare time before the first build with time spent inside Direct3D build calls. A long batch with short calls can include input preparation, barriers, post-build work or time off CPU. A long call can also include descheduling. These wall times cannot establish GPU execution time or driver fault. Do not add nested or concurrent durations.

Rows share the end timestamp, recording thread and originating title list in field C. Field A is nanoseconds. For `rtbatch`, A covers `record_jobs` only, excluding earlier copy refreshes and the following callback. B is the time to the first call in nanoseconds or `u64::MAX` when none ran. For `rtcalls`, A sums the calls and B counts them. For `rtpeak`, A is the longest call. B stores the top-level bit at 63, build flags at 32–62 and instance or geometry count at 0–31. No peak row is emitted for zero calls. Missing rows remain unknown.

## Command-list recycling

In the private package's `user.env` beside `options.ini`, use a focused selection such as

```ini
LARP_HANDOFF_CAPTURE=./capture/raw/handoff.csv
LARP_RECORDER_FEATURES=recycle,recording,submission,wakes,presentation
```

Without a capture path the recorder stays off. With a path, the default and `all` include `recycle`. Omit it from an explicit selection to skip lifecycle clock reads. Check the selected groups and unique run folder in `play.log`. Run `bin\recorder\recorder-inspect.exe logs\play.log` and open **Command-list recycling** on a slow frame. Each worker link opens that thread's activity.

Rows cover operations lasting at least 100 µs and are attributed at completion. A negative start means the work began before the frame. The first four operations split elapsed time into pool acquisition and the remaining scope, which includes unlocking. A long return only matters to a borrower if it delayed that borrower. Look for overlapping acquisition on the same pool. These wall times include scheduling delays and nested operations. Do not sum them or infer the lock owner from overlap alone.

In CSV `recycle` rows, A is elapsed nanoseconds, B is acquisition nanoseconds for pool operations (zero otherwise), C is the operation number. In order from 0 to 14 these are draw-state take, idle-list take, draw-state return, idle-list return, batch recycle, state clear, upload release, host release and scratch accounting, host clear, lease return, deferred cleanup, allocator reset and return, allocator open and list reset, host-list creation and reopen. The detailed return, state, upload and scratch scopes cover the batched list-reuse path. Batch and borrower timing also work on the fallback path.

## Ray-tracing preparation

In the private package's `user.env` beside `options.ini`, set one selection line. For example

```ini
LARP_HANDOFF_CAPTURE=./capture/raw/handoff.csv
LARP_RECORDER_FEATURES=rtprep,rtbuild,recording,listlinks,wakes,presentation
```

A capture path enables the recorder. The default selection and `all` include `rtprep`. Omit it from an explicit selection to skip its per-input clocks. Confirm the group and unique capture folder in `play.log`, run `bin\recorder\recorder-inspect.exe logs\play.log` and open **Ray-tracing preparation** for the slow frame. Follow the worker and list links and check the wake chain before attributing a delay. Timings include descheduling and clock overhead.

All five CSV events identify the title list in C. `rtprep` reports preparation nanoseconds in A and accepted jobs in B. At the same timestamp, `rtinputs` reports input translation nanoseconds and attempts including failures. `rtsize` reports sizing nanoseconds in A and placement including scratch selection in B. Both are nested within preparation. Rehydration does no ordinary placement. The remaining time includes description reads, cache handling and bookkeeping.

`rtrefresh` reports elapsed nanoseconds and the number of copy ranges before recording. `rtfinish` measures the callback after recording in nanoseconds, with B equal to 1 for rehydration and 0 for ordinary builds. These surround `rtbuild`, whose separate 100 µs threshold still applies. Missing rows can occur at window boundaries or on early exits.

## Packed index reads

In the test package's `user.env` beside `options.ini`, set the following for a focused capture.
Leave the feature line out for all groups. The group alone does not start recording.

```ini
LARP_HANDOFF_CAPTURE=./capture/raw/handoff.csv
LARP_RECORDER_FEATURES=packedreads,cpu,scheduler,wakes,presentation
```

Confirm the group and unique capture directory in `play.log`. Run `bin\recorder\recorder-inspect.exe logs\play.log`.
Open **Packed index reads** in the frame page or inspect `frames[].packed_reads` in `report.json`.
Each worker has separate header and block totals. Compare call count, failures, total and longest time.
One 4 ms read and forty 0.1 ms reads have the same total but different peaks. A dominant call exceeds half
the row total. Wall time includes descheduling and probe overhead. Check the worker's wake chain before
blaming a read for a frame delay.

`idxhead` and `idxblocks` measure complete reads. `idxkernel` and `idxblockkernel` measure their nested
kernel fallbacks. Never add fallback time to its parent. One row per nonempty category per completed build
or rehydrate batch records total nanoseconds in A, maximum nanoseconds in B, and failures in the upper
32 bits of C with attempts in the lower 32 bits. A batch belongs to its end frame and may span a boundary.
The original two-word header counts two attempts while the merged header counts one. Neither layout changes.
Missing rows, old captures and dropped events cannot establish a zero cost. No buffer addresses or contents
are recorded by these probes. Omit `packedreads` from an explicit selection to avoid per-read timing.

## Mutex ownership and scheduling

The current recorder series includes `mutexes` and `runnable` in `all`. In the private fixture’s
`user.env` beside `options.ini`, use the following for a focused trace. Keep the capture path
relative. The recorder creates a unique run directory automatically.

```ini
LARP_HANDOFF_CAPTURE=./capture/raw/handoff.csv
LARP_RECORDER_FEATURES=mutexes,runnable,scheduler,wakes,presentation
LARP_HANDOFF_SECONDS=141
```

In the Present thread timeline, select a single-object wait to open the frame’s recorded
handle events. For a total across several handles, select an individual handle number.
JSON exports the same distinct handles in `evidence.wait_handles`. A wait spanning
markers contributes only its overlapping time to each interval. Handle numbers can
be reused and do not identify a Windows object name.

Open the generated HTML at a slow frame. Follow the wait handle to the single matching
signal and inspect the worker’s contested acquisitions during that wait. Nested waits
overlap. Adding durations across threads overstates the delay.

* `mutexes` instruments the material setter registry (logical lock 1) on setter entry,
  exit and bind. It does not trace every OS mutex. A failed immediate acquisition
  followed by a blocking lock records elapsed acquisition time, including any scheduling
  delay. A hold runs from acquisition until immediately before unlock. Condition waits
  include reacquisition and remain separate. No lock address is exported.
* `runnable` samples Windows Ready, Standby and DeferredReady states without suspending
  threads or requesting elevation. The inspector shows the longest observed span in a
  sequence with an unchanged switch count. A lone observation gives no duration.
  Sampling can miss short delays and does not give the exact dispatch timestamp.
  Thread queries and recording hot locks add overhead. Use matching instrumentation
  for diagnostics and disable recording for acceptance comparisons.
* JSON `wait_chain` gives matched signals and the worker’s contended time within each
  wait of at least 1 ms, up to four levels and 48 links. The inspector matches successful
  waits by handle and time, not OS wake causality. The largest overlapping holder on the
  longest acquisition is reported in `mutexes[].owner`. A null owner means no matching
  hold was recorded. `runnable` and `scheduler_errors` describe observations and failures.
  Missing rows are not zero-duration measurements.

Raw `lockfast`, `lockwait` and `lockwake` rows store the lock ID in the low 32 bits of
`a` and the sub-microsecond remainder in its high bits. `b` and `c` are acquisition
(or condition) and hold nanoseconds. The row thread held the lock. `runready` uses
`a` for the observed thread, `b` for elapsed observed microseconds and `c` for state.
`runerror` gives the thread and query status. Reports assign sections to their end frame.

[Heap upload wait evidence](docs/Recorder.md#shared-graphics-heap-announcements-on-recordermain) · With the optional RecorderMain patch, select `mutexes` or `all` in `LARP_RECORDER_FEATURES` in the fixture’s `user.env`. Inspect lock 65 separately from material setters in HTML and JSON.

[Upload submission timing](docs/Recorder.md#upload-submission-timing) · With the RecorderMain upload overlay,
use `LARP_RECORDER_FEATURES=submission,presentation` in the isolated fixture's
`user.env` beside `options.ini`, or keep the recorder default `all`.
Check CPU submission slices against `execpart` in the raw capture.
Durations are exclusive wall time in microseconds (HTML shows ms).
A slow queue call alone cannot identify GPU execution time.

## Indirect command recording

In the private package's `user.env` beside `options.ini`, select one feature
list. The recorder stays off without a capture path. With one, omitting the
selector or using `all` includes `indirect` by default.

```ini
LARP_HANDOFF_CAPTURE=./capture/raw/handoff.csv
LARP_RECORDER_FEATURES=presentation,submission,wakes,indirect
```

Confirm `indirect` in the selection logged in play.log. Run
`bin/recorder/recorder-inspect.exe logs/play.log` and open **Indirect command
recording** in a frame or read `indirect_recording` in report.json. Each
row gives the worker, count, total CPU wall time in nanoseconds and the
longest call's time, pipeline and maximum command count. Calls are assigned
to the frame where they end. Concurrent workers overlap. Empty rows mean
no recorded calls. Check the selector, capture window and lost events first.

### Concurrent first binds

In the private package’s `user.env` beside `options.ini`, use a capture
path and a single feature selector. Without a capture path recording is
off. The default selection and `all` already include these groups.

```ini
LARP_HANDOFF_CAPTURE=./capture/raw/handoff.csv
LARP_RECORDER_FEATURES=presentation,bindphases,psouse,wakes
```

Verify the groups in play.log and run `bin/recorder/recorder-inspect.exe logs/play.log`.
**Concurrent first binds** in HTML and `first_bind_matches` in each JSON
frame pair an admission peak with a different worker’s unique recorded
first call for the same pipeline within the bind. Times in JSON are µs
from the capture clock or durations in µs. The linked pipeline and threads
show the underlying events. Admission includes entry overhead. The match
does not measure mutex hold time or prove that one worker blocked another.
Do not sum overlapping spans. Missing groups, short or cross-frame calls,
ambiguous identities and dropped events can all leave no match. This is
offline analysis and works on older captures with the required groups.


### Mip read timing on RecorderMain

In the private fixture's user.env beside options.ini, set one selector.
Merge these names into any existing list. The default all includes them.

```ini
LARP_HANDOFF_CAPTURE=./capture/raw/handoff.csv
LARP_RECORDER_FEATURES=presentation,memory,storage
```

Rebuild the host with the mip request recorder patch and rebuild the
Rust inspector. Open a slow frame's **Mip read requests** table for
per-thread stage totals and peaks. The same rows are in mip_read_steps
in report.json (nanoseconds). Memory measures buffer acquisition and
clearing separately. Storage measures registration and request issue.
A synchronous request can return before storage finishes.


### Streaming job timing

In the same private user.env, include storage in LARP_RECORDER_FEATURES
with capture enabled as above. Rebuild the instrumented host and inspector.
The Mip read requests table and mip_read_steps JSON now include job setup
and drops, loads, and publication. Loads include the nested reads. Count
each job once, in the frame where it finishes.


### Split worker timing

For experimental split scheduling, use the submission recorder group in
user.env and open **Worker jobs** in the Rust report or worker_jobs in JSON.
See [split job gates](docs/Recorder.md#split-job-gates) for the optional
patch order, limits and examples.


### Split queue timing

Use the submission recorder group with split scheduling in private user.env.
See [queue timing](docs/Recorder.md#split-queue-timing) for the optional patch,
Job queue table and job_queue JSON fields.


### Native texture diagnostics

In private user.env beside options.ini, enable capture and include memory
in LARP_RECORDER_FEATURES (all by default). For example, use
LARP_RECORDER_FEATURES=presentation,memory,wakes,bindphases. Verify the
selection in play.log and compare Texture creation in HTML (ms) with
texture_calls in JSON (duration_ns, end_us). See [scope and replay](docs/Recorder.md#native-texture-creation-timing).

The optional [graphics startup probe](docs/Recorder.md#graphics-startup-coverage-probe) adds cache keys and startup preparation times to slow first calls in HTML and JSON. Select psouse in LARP_RECORDER_FEATURES in the isolated user.env beside options.ini.

### Mip buffer acquisition

Use the optional [acquisition patch](patches/recorder/first/compat-01d42d5/compat-mip-acquisition/integration.patch)
and the current Rust inspector. In the private Series X user.env beside
options.ini add LARP_RECORDER_FEATURES=memory,storage,presentation,wakes
to an enabled capture. All groups are selected by default. Check handoff.csv
for mipfresh, mipreuse or mipbusy and the complete row for loss. The
[Mip timing guide](docs/Recorder.md#mip-buffer-acquisition) explains the
units, thread cycles, and limits of attribution.
