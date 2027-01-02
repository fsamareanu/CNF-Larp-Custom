# Flight recorder manual

Use a private [recorder build](../README.md#optional-flight-recorder) with matching replacement shaders. Keep your regular installation separate. All paths below start at the private package root, the folder that contains `options.ini` and the `bin` directory.

## Relay conditions

With capture enabled, use `LARP_RECORDER_FEATURES=presentation,submission,gpu`
in private `user.env` beside `options.ini` or leave `all` selected. Verify
the groups in play.log. The GPU group records `relay` rows with elapsed
microseconds in A and the host wait condition in B. Submission adds context.
Read **Submission relay waits** or JSON `relay_waits` for each interval.
For instance, condition 8 means the outstanding list limit was reached.
The threshold depends on the build. This identifies the caller’s dependency.
It cannot distinguish a delayed fence notification from slow host retirement.
Avoid adding nested waits to the surrounding call. Unknown codes stay numeric.

## Submission slices

Set the capture path and `LARP_RECORDER_FEATURES=presentation,submission` in private
`user.env` beside `options.ini` or leave the selector at `all`. Confirm the path
in play.log and check handoff.csv for `execpart` rows and zero drops.
RecorderMain writes exclusive CPU wall-time slices of at least 100 µs. A gives
microseconds, B the stage ID and C the nesting depth. The HTML submission
table and JSON `submission_slices` assign each whole slice to its ending
interval. A parent pauses for nested scopes, even short ones. Separate threads
can overlap. Missing rows do not imply zero cost. Execute includes signaling,
and elapsed time includes descheduling. These rows cannot establish GPU duration.

The same selector includes texture stages. In older traces stage 11 covers
texture work, pool first uses and open buffer updates together. New traces
separate mip maintenance, relocation, dequeue, texture lookup and creation,
list preparation, wave planning, barrier recording, copy recording, final
transitions, publication, slot lookup and descriptor remakes (32–43).
The event drain, due slot flips, linger processing, pool first uses and
open buffer updates are 44–48. The threshold applies to each contiguous
slice, including each wave. Many fast calls can go unreported.

## Pipeline first use

In RecorderMain, use the private package’s `user.env` beside `options.ini` with
the capture path and `LARP_RECORDER_FEATURES=presentation,shaders,wakes`.
With recording enabled, the default `all` includes `shaders`. Verify selection
in play.log and look for `psowait` and `psomake` in handoff.csv. Older builds
cannot identify which worker requested a pending pipeline from blob timing alone.

A is elapsed CPU wall time in microseconds. B is the FNV-1a hash of the pending
key, distinct from the driver blob name. C identifies the pending object in this
process. Never compare C across runs. The HTML **Pipeline first use** table and
JSON `pipeline_first_use` contain waits ending in each interval. A maker must
overlap the wait and match both identifiers uniquely, even across frame boundaries.
A null maker means no unique match. A budgeted wait can return before completion.
Wait paths include scheduling and possible inline work. Maker, driver and wait
spans can nest, so never add them together. The probes do not time GPU execution.

## Recorder on LarpCity 01d42d5

For this revision, put `LARP_RECORDER_FEATURES=presentation,rtprep,rtbuild,wakes`
in the private package’s `user.env` beside `options.ini` with a capture path.
The default `all` includes both RT groups. Check the groups in `play.log` and
verify actual rows in that run’s `handoff.csv`. A missing row is not a zero.
Times are CPU nanoseconds, including time descheduled. No GPU timestamps are inferred.

- Preparation includes batch decoding. Input timing covers individual translations
  after decoding. Placement includes reservation and scratch lookup, even on refusal.
  The job count is the vector length, including refusal markers.
- Refresh covers each list part’s copies. A batch covers all runs in that part
  after refresh, including the nested build calls. Only batches of at least
  100 µs emit build rows. Keep separate parts with the same title list distinct
  by timestamp and thread. Compaction runs separately. This revision has no
  post-record callback, so the older `rtfinish` event does not apply.

For the measured bind variant see [Recover the diagnostic build](#recover-the-diagnostic-build).

Use PowerShell 7.4 or later from the project root. Choose a fresh output directory.

```powershell
./Build.ps1 -Series RecorderMain -Output ./build/recorder-main -SourceOnly
```

Omit `-SourceOnly` to compile and package the recorder and Rust inspector. The
[lock](../configuration/recorder-main.json) verifies the
[LarpCity revision](https://git.larpcity.xyz/larpcity/larp/commit/01d42d501e2310af5358f2f4069841a8da525b05),
[original integration](../patches/recorder/first/compat-01d42d5/integration.patch),
[dispatch probe](../patches/recorder/first/compat-01d42d5/compat-dispatch/integration.patch),
[RT timing](../patches/recorder/first/compat-01d42d5/compat-rt/integration.patch),
[pending pipeline timing](../patches/recorder/first/compat-01d42d5/compat-psowait/integration.patch),
[submission timing](../patches/recorder/first/compat-01d42d5/compat-execute/integration.patch) and
[texture stages](../patches/recorder/first/compat-01d42d5/compat-textures/integration.patch) with each resulting tree. The [RT manifest correction](../patches/recorder/first/compat-01d42d5/compat-rtmanifest/integration.patch)
registers `rt/timing.rs` in the pipeline source fingerprint. Expect a new warm
manifest for this revision. Verify loading before comparing gameplay. Run
`cargo test --release --locked -p larp-gpu --test pipeline_sources` after
adding any recorder module below a covered source directory.
Stop at `dispatchTree` for the dispatch-only revision.
Older RecorderMain builds accepted the RT selectors without emitting RT timings. To reproduce pre-probe experiments from their original
hashes, stop at the integrationTree in the lock. Older captures can contain
bind samples without any dispatch issue measurements.
This ports the RecorderSampler series from tree `f8ff43eecdf56c3025b812beae81cb38d7f5c971`
with the sampler attribution below. It excludes donor gameplay and fork tuning patches.
Capture remains opt-in. Use the same [capture settings](#capture-a-slow-frame)
and [output paths](#output-paths) as before. No launcher change is needed.

- The submission lock span covers the shared acquisition in both submission paths.
- Packed reads count one eight-byte header and the actual records read, including
  scratch-buffer fallback. Kernel timings cover only calls that reach the kernel.
- Mip timing includes pool lookup and zeroing. It does not distinguish a pool hit
  from a fresh allocation. Sleep timing includes upstream load-wait handling.
- Both presentation paths mark the presentation helper and its return, before
  subsequent queue signalling. The interval includes wrapper work.
- For unmodified upstream comparisons use `LARP_LOG_FRAME_TIMES=1` on both sides.
  The port also supports the existing `LARP_LOG_FRAME_INTERVALS=1` log format.
  Use one format per run. Recorder controls are runtime-only. Warm the new
  executable before comparing it against another build.

## Recorder-first replay

The [main adaptation](../patches/recorder/first/compat-main/01-recorder.patch) targets [cc19ff3](https://github.com/larpcity/larp/tree/cc19ff33895831cb36d55e4f6ad0d1db10a66774). The [original](../patches/recorder/first/01-recorder.patch) remains available for v1.3.1. It has no dependency on DILIH. This 17-file diff adds 1,056 lines and removes four, including the Rust library and its tests. It uses the existing frame counter, starts on DLSS creation and records presentation, queue execution, GPU timestamps, selected locks, waits, fences, Reflex, pipeline creation, allocator recycling and mip allocation. Collection is opt-in. Existing Windows FFI reads thread cycles and memory state. Recording does not change shader translation. No performance gain is claimed.

The [recorder manifest patch](../patches/recorder/first/compat-main/03-recorder-manifest.patch) follows the optional sampler and precedes the DILIH gameplay patches. It uses the [upstream runtime-only rule](https://github.com/larpcity/larp/pull/6640) for the three handoff settings, two recorder settings and five CPU sampling settings. Only the exact names in the patch qualify. Changing a capture destination or toggling recording no longer invalidates the warm manifest on the same build. The manifest source fingerprint changes once when moving to this build. Warm it before scoring.

Keep the pipeline directory path fixed while comparing captures. Restore independent copies of the same seed to that path between runs with the game closed. The path itself contributes to the identity. Keep separate capture directories and verify manifest reuse in each log.

On main, `submitlock` times acquisition after the sweep in both synchronous and late submission. For a split batch it measures the single shared acquisition. It excludes FIFO queue time and work inside the lock. The `dxgi` to `returned` interval includes the graphics turn and the title presentation helper. It cannot isolate driver time. The separate frame-generation pacer does not emit these markers. GPU timestamps are recorded before taking the phase aggregation lock. Both standalone stages keep ordinary mip allocation and exclude the reserve worker. Further donor events require corresponding host hooks.

Use the [README commands](../README.md#optional-flight-recorder) with a fresh output path. The optional RecorderSampler series adds [02](../patches/DILIH/recorder/02-dilih-cpu-sampler.patch), the original CPU sampler and tests from [ParkerMcI, DILIH v1.4](https://github.com/RicerBoy/DropItLikeItsHot/tree/c5f92c0f9d79d53ee811366598148e6f41538a87/crates/larp-gpu/src), followed by [03](../patches/DILIH/recorder/03-sampler-adapter.patch), which moves it into the recorder and serializes stack dumps with sampling. See also the [earlier sampler work](https://github.com/RicerBoy/DropItLikeItsHot/commit/fb2de76610d77e8deb15999672075bfc7aebd14b) and the source credits to Nipeno for trigger-file support. GPL-3.0-or-later. The standalone workspace below includes the optional sampler. Recorder alone has no CPU stack provider.

The same Rust inspector and tests serve every series. Build only the inspector with `./scripts/Build-Recorder.ps1 -Output $out -Test`. Use `./scripts/Test-Recorder.ps1 -Output $out` on staged sources for library tests, the [host contract](../crates/larp-recorder/tests/host.rs), a [synthetic capture](../crates/larp-recorder/examples/capture.rs) and report checks. The synthetic delay checks attribution and output formats only. Keep generated files private. No game launch is needed.

## Output paths

Raw recording requires an explicit template. In `user.env` beside `options.ini`, set the following.

```ini
LARP_HANDOFF_CAPTURE=./capture/raw/handoff.csv
# Optional report destination. Leave unset for capture/reports.
# LARP_RECORDER_REPORT_DIR=./my-reports
```

With the package root as the launcher working directory, two launches might produce these paths.

```text
capture/raw/run-1797230051309-33476-000/handoff.csv
capture/raw/run-1797230052977-14264-000/handoff.csv
capture/reports/run-1797230051309-33476-000/index.html
capture/reports/run-1797230052977-14264-000/index.html
```

Each raw run atomically reserves a new folder. Use the actual path printed in the log. The inspector reuses that folder name under the report root and advances the sequence on collision. For a loose CSV without a run ID it generates an ID from the export time and process. Existing captures remain valid.

Report location precedence, highest first, is `--output-dir DIR`, the process environment variable `LARP_RECORDER_REPORT_DIR`, the last literal assignment to that key in the package's `user.env`, then `capture/reports`. The inspector reads only this setting without executing the launcher. Use an unquoted literal in the file. Relative switch values resolve from the package root for `bin/recorder/recorder-inspect.exe`. A standalone executable outside that layout uses its own directory as the root and ignores unrelated configuration files. CLI paths resolve from the caller's current directory. Missing directories are created. This is an offline output preference only. It never changes sampling or raw output.

## Machine analysis

Run `bin/recorder/recorder-inspect.exe <capture.csv> --skip-ms 0` to include startup. The default skips 3,000 ms. Optionally supply `--end-ms` and `--frame`. The fresh analysis folder includes the following files alongside HTML and CSV.

- **report.json** uses schema `larp.recorder.v1`. The capture section records requested groups and whole-file event counts. The summary and frames use only complete intervals in the selected window. Times ending in _us are microseconds and _ns are nanoseconds. FPS uses elapsed time. Percentiles are nearest rank. Spike counts are strictly above each threshold.
- **analysis-prompt.md** is a local copy of the [agent instructions](../scripts/recorder_prompt.md). Give both files to an agent. Check data before sharing. The JSON includes local thread and frame IDs but omits raw pointers, input paths and arbitrary log text.

The inspector recognizes 73 named event types across hosts. Missing whole-file evidence appears as null in JSON, a blank summary CSV cell and a name under **Capture coverage → Not observed** in HTML. **Before Present ms** displays `before_present_us` in milliseconds from the previous return to the same thread’s Present marker. It overlaps other timings and cannot identify what blocked the thread. A dash indicates an unpaired marker. These are offline presentation changes. No new switches or capture are required. Counts and coverage do not establish that a probe ran on every frame. A zero represents no recorded contribution for a channel observed elsewhere in the file. Unrecognized names are counted separately without inferred semantics. Title spans partition the interval. Parallel activity, stage clocks, wake candidates and nested work can overlap. Never sum them to infer a root cause. Use the frame IDs to inspect evidence in HTML.

## Combined recorder compatibility path


The [crate](../crates/larp-recorder/src/lib.rs) needs a Windows x64 Rust toolchain and the locked dependencies in [the recorder workspace](../crates/Cargo.toml). It has no renderer or game dependency. `prepare(frame_callback, user_dir)` registers the first host once. Supply a nonblocking function returning the current frame number and a static directory name for CPU profiles. Call `begin()` at the capture origin. The GPU adapter uses frame start for registration and the existing DLSS initialization hook for the origin. The HLE and GPU probes still record the actual operations, including lock, wait and submission spans. The crate does not intercept unrelated processes.

`-Baseline` includes the selected [#1780](https://github.com/larpcity/larp/pull/1780) preparation changes. Use `-ComputePriming` for its control. Use the same recorder variant and selectors in both arms. Add `-LegacyRecorder` on a fresh source tree to replay the previous in-tree recorder. No deployment is required. The Rust inspector still goes to `bin/recorder`, and the CSV, unique capture folder, log announcement and HTML formats are unchanged.

### Test without the game

Run the following from the project root. The example uses synthetic events and a child shell so the four environment values cannot leak into a game launch. It reports a unique CSV path. Treat its intervals as a format check only.

```powershell
cargo test --locked --manifest-path crates/Cargo.toml -p larp-recorder
pwsh -NoProfile -Command {
    $env:LARP_HANDOFF_CAPTURE = './build/samples/handoff.csv'
    $env:LARP_HANDOFF_SECONDS = '1'
    $env:LARP_HANDOFF_DELAY_MS = '0'
    $env:LARP_RECORDER_FEATURES = 'presentation'
    cargo run --locked --manifest-path crates/Cargo.toml -p larp-recorder --example capture
}
```

Pass the printed path to `bin/recorder/recorder-inspect.exe` with `--skip-ms 0`. Expect three measured intervals and one deliberately slow interval. For real captures use the private package's `user.env` beside `options.ini`, as described below. Omit the capture line to switch recording off.

### Maintaining the adapter

The [integration patch](../patches/recorder/compat-standalone/integration.patch) applies directly to the LarpCity v1.3.1 plus DILIH v1.4 tree `17ed4c1d53f6e6154d10b5fa9620f57eafe24336`. It produces `3b7c9d2b87eb0ae68dc7033428cb5e0c537fdbc5`. Historical production replay adds the [slots patch](Performance.md#reserve-provenance) here to reconstruct `23c35ed796eb8a76215c82909dce9dd098ad2571`. The [fresh upload adaptation](../patches/prod/115874d7ebbf82374c572afcd28abca9259a0336/compat-fresh-object-uploads/modular.patch) only refreshes context beside the recorder startup call. The 29 original patches are archived byte-for-byte under `patches/legacy/recorder` for `-LegacyRecorder`.

**Scope and cost.** This is a private diagnostic for `goal:frame-pacing-perf`. Reproduce slow submissions with the same route and selectors in both arms. The standalone example tests the report pipeline independently. The combined diff includes the existing probes in 31 host Rust files (1,349 additions and 88 deletions excluding moved CPU sampler files). Extraction alone changes seven lines across two host Rust files. It reuses Windows sampling and its unsafe FFI behind a safe frame callback. Disabled probes still check collection state. Enabled spans, sampling and asynchronous output can perturb timing. No new runtime setting or performance gain is claimed for extraction. Cache impact is **NONE**. Pipeline probes time existing lookups without changing blob names or identity.

Maintain the standalone sources first. Regenerate the full-index Git diff from the input tree above to the recorder-only tree with rename detection. Exclude performance patches. Verify every stage with `scripts/Apply-Recorder.ps1 -Baseline` and the historical path with `-Baseline -LegacyRecorder`, each from fresh sources. The script compares the staged manifest and every runtime Rust source against the standalone workspace, allowing only line-ending differences. The standalone example and contract test stay outside the LARP workspace. Keep all new selectors documented here and in the README.

## Fresh object upload experiment

Use the optional `-FreshObjectUploads` build described in the [README](../README.md#optional-flight-recorder). For the counters, set both lines in the private fixture’s `user.env` beside `options.ini` and keep them identical in the control. They enable diagnostic logging and can affect timing.

```text
LARP_SUBMIT_TIMES=1
LARP_LOG_SLOW_SUBMIT=1
```

Look for `fresh 64 KiB uploads since startup` in `play.log` with frame summaries enabled. Hits and misses are cumulative counts for eligible 64 KiB direct object requests. Compare differences across the same interval. A miss uses normal allocation, including when another consumer holds the queue. Other sizes bypass the reserve. A missing line does not establish zero misses. The base reserve holds at most 768 unused resources including one pending send. Used resources follow ordinary retirement and never reenter the reserve.

For the first-sweep experiment, build the control with `-FreshObjectUploads` and the candidate with `-FirstSweepUploads`. The candidate can hold an additional 1,024 mapped buffers (64 MiB) before the first sweep. Any remaining extra buffers drain on subsequent eligible requests. Only the base reserve refills after the first sweep starts. The two builds use identical counters. Compare the change in misses across entry, first full pass duration and time between presents. Score later gameplay separately to check for displaced stalls.

## Capture a slow frame

1. Create or edit **`user.env` beside `options.ini`**. Use one literal assignment per line. Replace any previous assignments for these names. Keep comments on separate lines. Leave the shipped launcher unchanged.
2. For a 140-second route with a little extra coverage, use the following settings.

```text
LARP_HANDOFF_CAPTURE=./capture/raw/handoff.csv
LARP_HANDOFF_SECONDS=146
LARP_RECORDER_FEATURES=wakes,submission,memory,presentation
```

3. Launch the private Series X package as usual. By default the clock starts at the first DLSS initialization. See [capture triggers](#recordermain-capture-triggers) for other modes. Allow at least another second after collection ends for export. Close normally and check `logs/play.log` for `handoff recorder selection` and `Recorder capture folder:`.
4. Each launch creates a unique `capture/raw/run-<epoch-ms>-<pid>-<counter>/` directory. Keep the CSV, any CPU profile and matching log private. Check the final CSV row for `complete`, the event count, dropped count and selected group mask. Reject incomplete captures and captures with drops.
5. From the package root, run the Rust tool. It uses the logged directory by default. The second example selects a specific archived frame. Replace the example directory and number.

```bat
bin\recorder\recorder-inspect.exe --skip-ms 3000 --end-ms 140000
bin\recorder\recorder-inspect.exe capture\raw\run-123456789-1234-000\handoff.csv --frame 19243
```

Open the printed analysis directory’s `index.html` in Microsoft Edge. Use `frames.csv` for every measured interval and `spikes.csv` for outliers. Report times are relative to capture start. Set `--skip-ms 0` to include entry where two Present returns are available. Keep the initial hitch separate from recurring gameplay frames.

## Select metrics

Without a nonempty `LARP_HANDOFF_CAPTURE` the recorder stays off. The default duration is 15 seconds, bounded to 1–600 seconds. Optional `LARP_HANDOFF_DELAY_MS` delays the start by 0–3,600,000 ms. It defaults to zero.

Use one `LARP_RECORDER_FEATURES` line. A missing or blank value selects `all`. Use `none` alone to disable recording, or remove the capture path. Independent profilers may still run. An invalid name or empty comma-separated element disables recording and logs a warning. Every enabled selection includes Present and return anchors.

| Name | What it records |
| --- | --- |
| `wakes` | Single-object waits of at least 100 µs, wait caller and result, fence notifications and successful imported event, semaphore and mutex signals |
| `scheduler` | Waits, sleeps, fence requests and sets, plus thread work counters with CPU sampling. Add `wakes` for caller and signal details. |
| `cpu` | Sampled thread and stack offsets. Sampling can perturb timing. |
| `submission` | Queue tickets, drains, list counts and exclusive worker stage times in ns. The offline report shows measured and uncovered time per batch in ms. |
| `memory` | Mip allocations, reserve hits, retirements and memory pressure |
| `locks` | Submission, mip and descriptor lock timing |
| `presentation` | Presentation entry, pacing, Reflex, cap waits and DXGI markers |
| `gpu` | GPU timeline and fence relay activity |
| `recycle` | List reuse, recycling, allocator resets and pool acquisition times. |
| `rtprep` | Input translation, sizing, placement, refresh and callback timing. |
| `packedreads` | Packed index header and block reads, including kernel fallback counts, failures, totals and peaks. |
| `mutexes` | Contested acquisition time, hold duration and overlapping owners for instrumented locks. |
| `runnable` | Ready thread observations and scheduling delay bounds. |
| `rtbuild` | CPU time before and inside ray-tracing builds, slowest call and title list. |
| `psouse` | Prior and overlapping calls on a host pipeline wrapper for SetPipelineState calls ≥100 µs. |
| `quiet` | With `cpu`, sample recently active workers once after 12 ms without observed cycle progress. |
| `dispatchsample` | Samples compute binding and dispatch issue time separately, including calls below 100 µs. |
| `bindphases` | Includes pipeline call timing and the longest contiguous section of each slow bind. Included in all. |
| `pipelinebind` | Slow binds with SetPipelineState duration in µs, included in all |
| `listlinks` | Submission timing plus FIFO ticket, command-list identity and slot, included in all |
| `recording` | Command recording, binding and command counts |
| `descriptors` | Selection, resolution, heap and publication work |
| `shaders` | Pipeline identifiers, blob use and creation time |
| `storage` | Queue, read, unpack and landing times |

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

- **Pipeline binding** separates CPU wall time inside SetPipelineState from other work in slow binds, including time descheduled. Unchanged means no call. Unknown means missing or invalid timing. The overlap column covers the enclosing bind, never an inferred GPU stall. Only binds of at least 100 µs are recorded. The extra timer runs on changed pipelines only with `pipelinebind` selected. In `bind` rows, a is total µs, b is 0 for graphics or 1 for compute, and c is 0 for unknown, 1 for unchanged or 2 plus call µs.
- **Submission queue** joins the longest drain on the Present thread to the covering batch even when the completion record arrives later. Check earlier batches for work that kept a fast target queued. Up to 32 preceding overlapping batches are shown. Run overlap is an estimate from completion time and duration. Stage time is for the whole batch. Most means the limit on outstanding lists. The timeline cannot identify a single guilty list in a merged batch. A `ticketlist` row stores FIFO ticket, process-local list identity and zero-based submission slot. Recording scales with submitted lists. Missing identities can mean an older capture, a capture boundary or a synchronous path.
- **Worker handoff** links thread IDs, call sites and handles to observed waits, releases and overlapping work. Counts on these pages only cover retained records. A caller offset needs matching symbols for a function name. No title job name is inferred. A worker can finish several jobs inside one interval.
- **Sender batches** use the existing `wakes,recording,presentation` groups or `all` in `LARP_RECORDER_FEATURES`. No extra runtime events are needed. Each matched sender shows the largest nonempty batch by draws plus compute dispatches that closed during the wait before release. Counts cover the recording thread between closes. The report requires a previous count on that thread and one matching reset in the retained window. Missing or ambiguous boundaries leave the batch out. Elapsed and overlapping milliseconds measure wall time from reset to the count at close. The overlap can include scheduling and other work. Counts cover the whole batch, even when it began before the wait. Never sum nested waits or treat overlap as time saved by removing a batch.

## Automatic slowdown explanations

Use the `user.env` example above. No additional switch is required. Rerun the Rust inspector on an existing capture to refresh the HTML. Select a frame number and read **What slowed this frame?**.

The tool compares the interval with a different frame within five seconds that took at most 25 ms. It prefers comparable list, draw and dispatch counts, allowing up to 50% combined relative difference. Zero counts can reflect disabled metrics. A peer is an approximation. Without one the report withholds the comparison.

The largest increase in exclusive time identifies where the delay appeared. It can exceed the net change if another stage got faster. For waits with one matching imported signal, the tool checks what the signaling thread did during the title wait up to the signal. It counts recorded waits and mip allocation spans once and clips them to that overlap. It also looks for a matching signal for the longest nested wait.

A likely worker delay requires the added observed time to cover at least half the increase in title waits after allowing for unmatched peer waits. Missing events, incomplete coverage, reused handles and scheduling delays limit that inference. No match means unknown. A signal does not prove which job caused the delay. The analysis uses the saved CSV and adds no runtime instrumentation.

### Memory samples

Use `LARP_RECORDER_FEATURES=all` or include `memory` in the comma-separated list in the private package's `user.env`. Keep the capture switch enabled as described above. The writer already polls Windows about every 250 ms. Existing CSVs containing `pressure` events can be inspected again without another run.

Expand **Memory** in the report for the measured minima and individual readings. Each frame detail links to the latest reading in the selected window at or before frame end. The inspector rejects readings older than 500 ms. No matching reading leaves a null link in JSON. A measured zero remains zero. The memory table uses MiB and shows the sample age on each linked frame.

The raw `pressure` fields are available physical RAM in bytes, remaining commit allowance for the process in bytes and system physical load in percent. The JSON array `memory_samples` stores those as `available_ram_bytes`, `commit_headroom_bytes` and `load_percent`. Join a frame's `memory_sample_us` to `at_us` using capture-relative microseconds. A sample may apply to multiple frames. Count unique samples when measuring time below a documented threshold. Samples alone cannot prove a paging stall or a specific worker decision. Compare with allocation, reserve-hit and wake events in the same window.

### Follow worker handoffs

Open **Worker handoff** in `index.html` or the standalone `handoff.html` for the worst frame (or the one selected with `--frame`). It appears for intervals over 35 ms with recorded waits of at least 1 ms on the same Present thread. The Rust inspector uses the existing `wakes` data without new runtime settings. Read indented waits as overlapping time. A short release-to-return gap in microseconds points to work before the release. A match alone cannot prove a race.

For example, run `bin\recorder\recorder-inspect.exe capture\raw\run-example\handoff.csv --frame 25106` from the private package root, replacing the path and frame number. Verify that the report lists `wakes` and zero drops. Keep `submission` and `recording` for workload comparisons. Without workload counters, matching zeroes can be misleading.

The table follows up to four levels and 48 waits in chronological order. Wait durations in ms are clipped to the parent and frame. Release to return measures µs from the start of a successful signaling call to the wait return, including any scheduling delay. Caller offsets are for this build. Only a successful wait with a unique observed matching release from another thread can lead to a sender. The preceding interval is retained to check for competing releases. Unresolved rows can reflect missing hooks, earlier waits, multiple signals or timeouts. Do not sum nested rows.

Observed CPU cycles in millions cover the first to last retained counter reading on each common signaling thread. Compare cycles per ms when frame lengths differ. Gaps between events, frequency changes and missing threads limit this estimate. If a workload peer is unavailable, the inspector may show the last interval of at most 25 ms within the preceding half second as context only. No job name or synchronization bug can be inferred from a handle alone.

### Timing patch and export fields

`scripts/Apply-RecorderTiming.ps1` verifies the exact source tree, patch SHA-256 and resulting tree using `configuration/recorder.json`. The standalone adapter adds the title hooks to LarpCity. The DILIH adapter also records FIFO queue depth, last ticket and merged batch sizes, worker runtime and drain duration. It preserves DILIH wait profiling independently. The source patches live under `patches/recorder/first/compat-main/05-timing-*.patch`. This final step uses existing recorder events without changing shader or pipeline identity.

The raw `present.a` value is 0x100 plus a mask of enabled timing probes. `timing_probe_mask` in JSON exports only the mask. Bits 1, 2, 4 and 8 represent waits, sites and releases, Sleep and FIFO respectively. A zero mask is a declaration that none was selected. A null mask means the declaration is unavailable. Enabled without a row means no qualifying event was observed, subject to drops. Each interval’s `evidence.title_us` contains exclusive microseconds including the residual `unknown`. `thread_cycles` is null if the cycle samples are unavailable or decrease. `quiet_snapshots` counts observations and `longest_execute_spacing_evidence` covers only that pair of markers.

## Read the longest handle wait

For an existing private run with `LARP_RECORDER_FEATURES=all` (the default), rerun the Rust inspector on its CSV. For a narrower capture, use `LARP_RECORDER_FEATURES=wakes,cpu,presentation` in the test launcher’s `user.env` beside `options.ini`, with capture and CPU sampling active. No new switch is required.

In the slow frame headline, follow the longest retained title wait and the longest overlapping wait at each successive sender, up to four levels. In JSON, `longest_wait_indices` selects those rows in `wait_chain` using zero-based indices. Durations are clipped to each parent. Never add them. A match means a single recorded signal, not proof of kernel wake causality. An unmatched wait ends the path. Check truncation and dropped events.

Each row counts usable sampled locations for the matched sender during the overlap through its signal. `sender_samples` of zero means no usable observations. `repeated_location` gives module number, decimal RVA and count for a unique most frequent location seen at least twice. HTML prints the RVA in hexadecimal. Resolve module numbers only with the same run’s CPU clock file. Zero offsets and unknown modules count separately in `unlocated_sender_samples`. A named library can report a function start instead of an exact instruction. With `wakes,cpu`, `last_sender_sample` shows the final sample within the matched wait up to the signal. Its `before_signal_us` measures sample age. Use the same build’s symbols for the LARP `caller_rva`, which may be available even when the module RVA is null. A missing sample is null. A repeat does not establish a fault, a spin loop or a duration.

Compare the specific `longest_title_call` name and `overlap_us` in JSON with the headline in `index.html`. This is one inclusive call clipped to the frame. It may contain other timings and can differ from the aggregate call span. An absent call is null. Unknown call codes remain numeric.

If the worst interval has one matching imported signal and a wait site, the report groups intervals up to and over 35 ms. The numerator counts frames whose longest wait has the same caller, signal type, signal caller and signaling thread. The denominator includes every frame in that group. The median covers only those matching waits, in milliseconds. Compare within one capture because thread IDs can change across launches.

Signal-heavy runs can produce millions of rows. Allow space for the CSV and check drops before comparing. Use `scheduler` without `wakes` when only aggregate wait timing is needed.

The report measures intervals between Present returns. Select the frame and inspect the title thread’s wait, drain and DXGI times in ms. Worker activity can overlap those spans. Adding worker times to frame time double-counts work.

- A successful wait has result `0x0`. A single matching signal is a candidate. Check its thread, caller and last observed completion. That completion may be unrelated.
- Multiple matches are ambiguous. No match means the wake source is unknown. An earlier signal, a reused handle, another API or a native call outside the observed title imports can prevent reliable attribution.
- `0x102` indicates timeout, `0xC0` an alertable I/O completion and `0xFFFFFFFF` failure. The report skips signal attribution for nonzero results. Older captures may lack caller and signal details.
- Compare the same time window with collection off. Sampling and event collection can alter scheduling. Never infer a performance gain from one recorded frame.

### Raw wake rows

CSV timestamps are microseconds from capture start. Sort by timestamp because threads export in batches. The cycle column is sampled at emission. Use timestamps for duration.

| Kind | a | b | c |
| --- | --- | --- | --- |
| `wait` | Elapsed µs | Handle | Windows wait result |
| `site` | Caller offset | Handle | Low 32 bits hold timeout in ms, with 4294967295 for infinite. Bit 32 indicates alertable. |
| `eventset`, `semaphore`, `mutex` | Handle | Caller offset | Successful call duration in µs |
| `ask` | Fence event handle | Requested value | Current value |
| `set` | Fence event handle | Relay delay in µs when available | Reserved |

Pair `site` with `wait` by timestamp, thread and handle. Signal rows use call entry time and are emitted after success. The report checks same-handle candidates within the observed wait and frame. It cannot establish the Windows scheduler’s exact wake dependency.

### Follow recorded objects

Keep the complete analysis directory together. Open `index.html` in Edge and select a highlighted frame. Click a thread, handle, call site, command list or submission ticket to open its activity in that frame in `frame-<number>.html`. Choose a linked activity such as `wait` to see its records on the selected thread. Use the explicit object guide for definitions. Open **Capture coverage** to see actual event counts and expand **Not observed** for missing channels. The inspector omits unavailable columns and empty evidence sections. A missing channel can mean an absent host hook, a disabled probe or no matching activity. Recorded zeroes remain visible. Use Back to follow a chain in reverse.

**Present thread timeline.** In the fixture’s `user.env` beside `options.ini`, keep the default `all` with capture enabled or use `LARP_RECORDER_FEATURES=submission,presentation` for the marker view. Verify event counts and drops. The inspector splits consecutive returns at the first same-thread Execute, Present, host and DXGI markers where available. It compares matching intervals with a nearby frame. Missing intermediate markers give broader intervals. Ambiguous boundaries or a thread change suppress the timeline. Execute spacing includes all intervening work. These elapsed milliseconds locate a delay but cannot establish its cause.

`report.json` stores the same intervals in `elapsed_phases_us` with `peer_id` and signed frame-minus-peer deltas in microseconds. Missing comparisons are null. Keep these separate from `title_us`. The legacy `largest_span` field ranks exclusive category totals, and `unknown` sums all unclassified time, potentially across multiple gaps.

**Wait coverage on the rebased source.** The final recorder timing patch observes imported single-object waits and Sleep calls lasting at least 100 µs. In the same private `user.env`, leave `LARP_RECORDER_FEATURES=all` with capture enabled or select `LARP_RECORDER_FEATURES=scheduler,wakes,submission,presentation,cpu,quiet`. The default remains off without a capture path. `scheduler` enables waits and Sleep, `wakes` adds wait sites and successful event, semaphore and mutex releases, and `submission` includes FIFO timing where the worker exists. Selecting `wakes` alone also enables waits. No spin or profiling option is required. Logging can affect timing, especially for frequent signals.

Open a frame in Edge and check **Timing probes enabled** and the dropped count. Each timeline row shows the exclusive calls clipped to its boundaries, the remaining elapsed time and available thread cycle differences. The longest Execute spacing overlaps the first Execute to Present interval. Quiet samples identify lack of observed cycle progress. Cycles cannot be converted to wait durations. Missing instrumentation, short calls, native waits outside the imported functions and scheduler delays can leave gaps. A signal candidate does not establish a wake dependency.

**Quiet sample names on Windows.** Keep `cpu-clock.txt` beside `handoff.csv` from the same run. With the optional sampler and `cpu,quiet` selected, the inspector checks named system modules against the Windows system directory. It reads local PE data without loading DLLs. It shows a function only when the DLL name, COFF timestamp, image size and exact export RVA match. Aliases share an address. Missing metadata, different versions, forwarded exports and inexact addresses retain numeric locations. In `report.json`, `quiet_samples` records the observed thread, offset in microseconds, module index, RVA and nullable export. A snapshot identifies the location at one instant. It cannot establish wait duration, handle or sender.

The timeline uses milliseconds from the preceding Present return. Select the longest bind to jump to the corresponding event. Reset and close boundaries suggest which list was being recorded. The same address can be reused. A matching signal is a candidate wake, and a batch duration covers all its tickets. Missing observations are unknown. The inspector reads the saved CSV again offline and requires no additional runtime flags.

### Check submission timing coverage

With `submission` selected in the existing `LARP_RECORDER_FEATURES` line in the private fixture’s `user.env` beside `options.ini` (also enabled by `all`), open a frame’s submission queue and expand the earlier batches. Verify zero drops. Compare the full worker run with the sum of its exclusive stage times. The report converts nanoseconds to milliseconds and shows the difference as time outside recorded stages. This can include descriptor preparation, waiting, scheduling or missing events. A large difference alone cannot distinguish them. Only overlap is clipped to the drain. Missing stage rows leave coverage unknown.

### Find the longest section of a slow bind

In the private package, add `bindphases` to the single `LARP_RECORDER_FEATURES` line in `user.env` beside `options.ini`. For example, use `LARP_RECORDER_FEATURES=wakes,submission,presentation,recording,listlinks,bindphases`. A blank selector or `all` includes it when capture is enabled. Check the selection and capture path in `play.log` and confirm zero drops. Select a frame and open a worker or its `bind` activity. A pipeline ID opens that pipeline’s observations within the frame. The ID is local to the process and can be reused.

This selector adds clock reads at section boundaries while capturing. Each bind lasting at least 100 µs gets one `bindpeak` row matched by thread and end timestamp. Fields a, b and c are the section number, elapsed microseconds and pipeline identity. In order from 0 through 10 the sections are initial setup, descriptor heaps, root signature, pipeline state, pipeline retention and depth bias, shader stage setup, descriptor tables and samplers, memory preparation, root constants, root views and acceleration structures, and unordered access views. The longest single section includes any descheduling. It can include SetPipelineState. Do not add it to the call or bind total. Missing or ambiguous matches show “No value recorded for this metric”. Omit `bindphases` from an explicit selector for lower overhead.

### Compute bursts

In the private fixture’s `user.env` beside `options.ini`, keep the existing capture path and use one selector line, for example `LARP_RECORDER_FEATURES=wakes,recording,presentation,dispatchsample`. The default `all` includes this group. Omit `dispatchsample` from an explicit list to turn it off. Verify the selector in `play.log` and open **Compute dispatch samples** under the slow frame in `index.html`. Follow
the worker and pipeline links for individual records. The same summaries appear
in `report.json` under `frames[].compute_samples`. Check the capture counts for
`bindprobe` and `dispatchprobe` separately. An empty array means no samples for
the frame. A missing median is null, even when the other operation was sampled.

Each recording thread samples one in 61 compute binds and independently one in 61 dispatch issue blocks. The counters can be at different positions. A bind can fail before dispatch. The issue block covers direct compute dispatch after clamping, including group-base selection, split calls or the overlap path. It excludes indirect calls and the subsequent output barriers. The median times measure CPU wall time in nanoseconds, including clock overhead. The leading section is the most frequent longest contiguous section among sampled binds. These frame-wide observations may span multiple lists. Periodic workloads can bias the sample. Do not multiply by 61 to infer total time or interpret the timings as GPU execution.

### Slow descriptor mirrors

In the private fixture’s `user.env` beside `options.ini`, include `descriptors` in `LARP_RECORDER_FEATURES` (also included by default in `all`). For a focused trace use `LARP_RECORDER_FEATURES=descriptors,presentation,locks` with the recorder enabled. A timed descriptor pass reports its longest individual section if it lasts at least 1 ms. Look for `descriptor mirror peak` in `play.log` or `mirrorpeak` in the capture. Existing `LARP_LOG_SLOW_SUBMIT=1` with `LARP_LOG_PICK_TIMES=1` also enables pass timing outside the capture window.

The Rust report identifies the reporting thread, descriptor slot and section. The pass ticket is local to descriptor timing. The timestamp is when the pass reports after unlocking. The section duration includes scheduling delays and is nested in mirror time. Do not add it to the pass total or infer contention from elapsed time alone. No peak can mean the threshold was not reached or recording was inactive. CSV fields are ticket, section in the high 32 bits with slot in the low 32 bits, and elapsed nanoseconds.

| Section | Work |
|---|---|
| 0 | Enter, lock stripe and read record |
| 1 | Check held or unchanged slot |
| 2 | Inspect previous slot before clearing |
| 3 | Write null descriptor and retire old reference |
| 4 | Remove buffer tracking |
| 5 | Forget texture registry entry and return |
| 6 | Clear stale buffer tracking and return |
| 7 | Check texture registry and holds |
| 8 | Update buffer tracking |
| 9 | Prepare deferred view |
| 10 | Create or resolve view |
| 11 | Publish descriptor metadata |
| 12 | Retain or retire resource and return |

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

### RecorderMain first-bind diagnostics

Use `LARP_RECORDER_FEATURES=pipelinebind,bindphases,psouse,wakes,cpu` in the isolated fixture’s `user.env`, or keep `all`. With compat-bindtimed, section 11 includes first-bind admission, scheduling and instrumentation before SetPipelineState. Section 3 covers pipeline state. Only the longest contiguous section is reported. Use the dedicated call time for the driver invocation. The wrapper-local use counter starts inside the first-bind guard, so waiting contenders are excluded from its overlap count. A zero prior count indicates the first observed call on that wrapper. The host pointer is not the pipeline creation hash. Changing selectors alone needs no rebuild. Applying the source overlay changed the pipeline warm manifest identity in testing. Warm each new build once and require a matching manifest load in the next log before scoring. Keep the original manifest and never rename it to force a match.

#### Recover the diagnostic build

Use the dedicated [recorder branch](https://github.com/fsamareanu/CNF-Larp-Custom/tree/recorder). It shares history with `1.3.1-2-dev`. Preserve recorder changes, tests, inspector and documentation together on `recorder` and integrate them into `1.3.1-2-dev`. Verify both remote refs and the replay after updates. The normal RecorderMain recipe
above is the control. Its recorder crate includes bind helpers but the
draw hooks require the separate [diagnostic patch](../patches/experiments/recorder-main/compat-bindtimed/integration.patch).
The offline Rust inspector and its tests live under `scripts/recorder_*`.
They can also analyze older captures. Missing hooks cannot be reconstructed.

In a fresh PowerShell 7.4+ session with the normal build prerequisites,
run from the repository root. Set `$withPerformancePair` to false to
reproduce only the diagnostic overlay. Never use the live folder as output.

```powershell
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
$withPerformancePair = $true
$out = Join-Path $PWD ("build/bind-" + [guid]::NewGuid().ToString('N'))
./Build.ps1 -Series RecorderMain -Output $out -SourceOnly
$src = Join-Path $out 'source'
$steps = [ordered]@{ bindtimed = 'b41067eabaf0be54c46020fa68c6941bf1aa91bf' }
if ($withPerformancePair) {
    $steps['material'] = '15ecea84942f907183b4604d6a32b14670055a6e'
    $steps['collect'] = '8cd2c642eb9538c65bc05425ddb7d2e05a81fe66'
}
foreach ($step in $steps.Keys) {
    $patch = Join-Path $PWD "patches/experiments/recorder-main/compat-$step/integration.patch"
    git -C $src apply --index $patch
    if ((git -C $src write-tree) -ne $steps[$step]) { throw "Unexpected tree after $step" }
}
git -C $src diff --exit-code
rustc --edition 2024 --test scripts/recorder_inspect.rs -o "$out/inspect-test.exe"
& "$out/inspect-test.exe" --quiet
./scripts/Compile.ps1 -Source $src -Output $out -StageShaders
```

Verify the raw capture has `bind` events. Look for `psouse` when
SetPipelineState takes at least 100 µs and inspect the matching thread,
frame and object. Counts before entry use the low 48 bits of column b.
The upper 16 bits count concurrent calls. Column a is elapsed microseconds
and c is the host object address. A short call can have no row. In reports
follow the longest wait chain to the sender and compare its last sampled
caller with measured call intervals on that same thread. Use matched symbols
for the executable. A CPU sample cannot establish the length of a driver call.
Keep captures, symbols and generated reports private.

### Stationary title workers on RecorderMain

Apply [compat-quiettitle](../patches/experiments/recorder-main/compat-quiettitle/integration.patch)
to RecorderMain for tree `2ae4b44a51538f617fdf35ba16033f4d783c9ad5`.
To include it in the timed build above, append the following entry before the replay loop.

```powershell
if ($withPerformancePair) {
    $steps['quiettitle'] = '47e0861c96415edcd1e122c15579b7842b793299'
}
```

Use `LARP_RECORDER_FEATURES=cpu,quiet,wakes,scheduler,runnable` or `all`
in the isolated package’s user.env with CPU sampling and capture enabled.
The sampler includes unnamed threads started in the title and the host.
After 12 ms without observed cycle progress it takes at most one snapshot
until new work, with at most four additional title snapshots per round.
Snapshots briefly suspend a thread and can perturb scheduling. Compare
identically instrumented runs. No change to the shader translator or PSO policy.

In the worker table the state query precedes the snapshot. The raw
`quietstate` row contains observed thread, Windows thread state and wait
reason. Only state 5 makes the reason meaningful. JSON `quiet_samples`
joins by sampler, timestamp and observed thread. Missing or ambiguous
state is null. `last_sender_state` records a quiet observation within
the sender’s wait interval, with age relative to the signal. The thread
may have changed state between observations. Neither the reason code nor
a return address identifies a specific handle or measures a wait duration.

### Shared graphics heap announcements on RecorderMain

Apply [compat-feedlock](../patches/experiments/recorder-main/compat-feedlock/integration.patch)
on RecorderMain for tree `cb27ab39ee120aef214ee126466e8a0664356f6a`.
After the material, collection and stationary worker steps above, append
this entry before the replay loop instead:

```powershell
$steps['feedlock'] = 'b5e5bb1c4a893c6b5a23ac173c6c1ca8ba68bd65'
```

With capture active, include `mutexes` in `LARP_RECORDER_FEATURES` in the
fixture's `user.env` or keep `all`. No separate switch. The existing lock
events retain the nanosecond wait, hold and release fraction. IDs 1–64
denote material setter locks (only 1 without sharding). ID 65 measures
the shared upload announcement lock. HTML and JSON label them separately.
Other IDs have no inferred identity.

The instrumented region is the queued writer in `queue_or_miss`, including
retries and exits after acquiring the lock. It excludes direct writes that
bypass the queue, draining, and unrelated uses of the mutex. An absent
owner can therefore mean an uninstrumented holder. The timestamp precedes
unlock and the event is published afterwards. Never sum waits on parallel
threads to estimate a frame delay. Follow the signals to the relevant
thread and compare only sections inside its critical interval. Lock
sampling changes acquisition timing, so match the instrumentation on both
arms. Existing captures cannot supply missing events.

## Transition timeline

For private RecorderMain builds apply [compat-view](../patches/recorder/first/compat-01d42d5/compat-view/integration.patch)
after the 01d42d5 recorder series (968b24bc54caf8d52287fc0f93c875dd0ec80a4a)
or after the sparse benchmark stack (c35da5565754c2066ccde81bd9dab006fb433ebc).
Expected trees respectively are f7bdedfe01d2c88a1ad1821ca63676107bb6b4a7 and
479d503e82cdb774f1c9e83a5dce3e23f87016bf. Cache keys are unchanged.
Keep the base benchmark available without this additional instrumentation.

In the private package user.env beside options.ini select
`LARP_RECORDER_FEATURES=presentation`, include presentation in a list, or
use all. The view row records the title reset bit, dispatch number and local
context identity before any upscaler recovery. A dispatch can be skipped later.
No image data is collected. Ordinary dispatches establish coverage. An old
capture without view rows cannot establish the absence of cuts.

Host before DXGI measures time between matching host and DXGI markers after
subtracting timed work on that thread. The internal operation is unmeasured.
A Present wrapper may finish after its frame returns. The inspector keeps
the original completion timestamp and ranks only the overlap with each frame.
This works on saved captures without new flags or a new game build.

Compile scripts/recorder_inspect.rs with rustc --edition 2024 -O. Pass the
matching play.log as input with the original capture folder available.
Use --skip-ms 0 to include startup. The HTML timeline and JSON transitions
list every reset request in a measured interval and match by time between
Present returns. Director changes, menu, loading and seat events are timed
from the recorder clock or legacy DLSS creation. They are contextual, with
approximate clock alignment. Ambiguous clock origins disable that overlay.
A raw CSV input retains reset markers alone. An unmarked visual cut can
still occur. The inspector never discards a frame on this evidence.

## Pipeline lead times

Apply [compat-lead](../patches/recorder/first/compat-01d42d5/compat-lead/integration.patch)
after compat-view. The resulting recorder-only tree is
21d175189f37c6a7c605a930d66c436b0f79f123. The sparse benchmark tree with
both overlays is 37407c7f331dc4935701a29d72a4257ff9650d6a.
Select shaders and presentation in private user.env with
`LARP_RECORDER_FEATURES=shaders,presentation` or select all.

The psodeclare and psofirst events mark title creation and the first
bind per wrapper. A holds warmed (bit 0) and make-result present (bit 1)
at observation time. C identifies a local pending address. The inspector
reports microseconds from a unique preceding marker at that address to
wait start. JSON pipeline_first_use includes declaration_lead_us and
first_bind_lead_us. A missing or ambiguous match is null. The history
begins when recording starts. Objects may predate it, and addresses
can be reused. These observations do not prove a scheduling decision.

## Upload submission timing

On RecorderMain apply [compat-upload](../patches/recorder/first/compat-01d42d5/compat-upload/integration.patch)
after compat-lead. The recorder-only tree becomes
89e79e2e1367ac8061ce0c1ea09706fcc9708da6 and the registered mesh benchmark
with view and lead becomes 6566d34ca478dc49ecb74b67d4a5ec024135a180.
In the private fixture's user.env beside options.ini, include
`LARP_RECORDER_FEATURES=submission,presentation` or keep all (the default
when recording). No additional selector is needed.

Inspect CPU submission slices in HTML or submission slices in JSON.
The existing execpart rows keep their end time, thread, duration in
microseconds, stage ID and depth. The 100 µs minimum applies to each
exclusive slice. Nested scopes pause the parent. Short children can be
absent. Do not add overlapping threads. IDs 49–58 cover gathering, routing,
publication, retirement and readbacks. IDs 59–64 cover ordering, list
acquisition, recording, close, execute and resource retention. IDs 65–69
separate the queue signal, retirement, direct flush, sparse preparation
and tile updates. IDs 70–72 cover inline and unbatched sends. Older captures
retain stage 12 without these details. A long CPU call does not measure
GPU execution time or prove why the thread stopped running.

Rebuild the Rust inspector and run its tests. Check the stage name,
thread and duration against raw execpart rows for the same frame.
A capture with no qualifying slice cannot rule out subthreshold work.

## RecorderMain capture triggers

Apply [compat-trigger](../patches/recorder/first/compat-01d42d5/compat-trigger/integration.patch)
after compat-upload on RecorderMain. The recorder-only tree changes from
`89e79e2e1367ac8061ce0c1ea09706fcc9708da6` to `9eaedf5f1a232ae9f6da755190625c98b0f148b9`.
Rebuild both the host and the inspector. There is no shader or pipeline cache change.

Enable one capture per launch in the package's `user.env` beside `options.ini`.
Use a single value for each key. This example records a hitch and 15 seconds of follow-up.

```ini
LARP_HANDOFF_CAPTURE=./capture/raw/handoff.csv
LARP_RECORDER_TRIGGER=hitch
LARP_RECORDER_HITCH_MS=35
LARP_HANDOFF_DELAY_MS=0
LARP_HANDOFF_SECONDS=15
```

| Trigger | Event |
| --- | --- |
| dlss (default) | First DLSS initialization. Requires DLSS. |
| gameplay | First qualifying loading screen ending, using the host's loading signal (at least one second with main-thread sleeps). Works without DLSS. A cutscene can follow. This does not detect player control. |
| present | First successful Present return. May include menus or loading. |
| manual | Find `Recorder manual trigger: create` in play.log and create an empty file named `start` without an extension at that exact path. The export thread checks about every 20 ms. |
| hitch | First gap between consecutive successful Present returns at least the threshold. Failure resets the pair. Includes loading and transitions. Measures frame spacing, not time inside Present. |

The threshold is an integer in milliseconds (1–5000, default 35).
Each process reserves a fresh `capture/raw/run-<timestamp>-<PID>-<sequence>/`
for the example path. A previous manual marker cannot start a new run.
The trigger alone does not enable recording. Keep presentation enabled if selecting
specific groups, for example `LARP_RECORDER_FEATURES=presentation,submission`.
Omit the selector for all default groups.

Delay is 0–3,600,000 ms (default 0) after the chosen event or after the
first success for hitch mode. Duration is 1–600 seconds (default 15).
Hitch mode watches up to 600 seconds after the delay, retains up to five
seconds before the hit (1,048,576 events maximum), then records for the
requested duration. Collection costs apply while armed. No hit means no
handoff CSV. Independent CPU sampling may still write output. Leave time
for export before closing the process.

Keep `trigger.txt` alongside `handoff.csv`. It stores the mode, hitch end and
interval in microseconds (both zero otherwise), and a history capacity flag.
The HTML trigger section and JSON `trigger` object identify the matching
frame when its complete interval is in the selection. A null frame means
there is no match. A true `prebuffer_truncated` warns that history reached
capacity. Hitch time is relative to arming. Pass the matching play.log to
the inspector for clock alignment. `Recorder clock` includes the signed
offset in microseconds at log emission. Legacy captures and dlss skip the
first 3000 ms by default. The other modes start at zero. Override with
`--skip-ms` and `--end-ms`. Use identical origins for matched benchmarks.

Run `cargo test --locked -p larp-recorder --lib` in the replayed workspace.
The process test exercises all five modes. Run the inspector tests and check
the trigger in both HTML and JSON against the captured Present returns.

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

Apply [compat-indirect](../patches/recorder/first/compat-01d42d5/compat-indirect/integration.patch)
after compat-trigger. The recorder-only tree becomes
`72b638927c76935f47fa5f0c59a80cff22155327` and the benchmark tree becomes
`9bbbd9cc9fda7686e3aeeadc7619a4fe73ff970f`. Rebuild the host and inspector.

The new group uses bit 24. The raw events `indirect` and `indirectsplit`
give elapsed nanoseconds in A, the command limit in B and the host pipeline
identity in C. The limit does not measure executed commands. Ordinary calls
include argument setup at the API boundary. Split sequences include the
whole sequence, group-base updates and binding invalidation. Each eligible
call emits one event while active. This adds clock and logging cost, so use
matched selectors. It measures CPU recording including descheduling, not
GPU execution. The sparse `dispatchsample` group remains separate.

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
Apply [compat-mip-requests](../patches/recorder/first/compat-01d42d5/compat-mip-requests/integration.patch)
after compat-indirect on 9bbbd9cc9fda7686e3aeeadc7619a4fe73ff970f
to produce 44b3a1a99dcc8beaba679303794dc96b188af8de. On the benchmark
with shared tables, 0dce4ff72edc3df04f3196b36946edde78bee130 produces
98cd3d69bdd4e4071d9cecfedddbb80dfd309ac9. No shader or pipeline changes.

- mipreg A/B/C are elapsed nanoseconds acquiring MIPS, preparing the
  locked state and registering the buffer, then releasing the lock and
  applying deferred work. The last part includes the deferred list transfer.
  No event is emitted inside MIPS. Worker startup and allocation precede A.
- mipissue A/B are elapsed nanoseconds resolving file offset and file
  object together, then calling the title read function. C is requested
  bytes. The event does not time asynchronous completion.
- The older mip event remains in memory. C is whole microseconds,
  rounded down separately for each allocation. Do not subtract it from
  a long interval and interpret the remainder as a lock wait.

Wall times include scheduling delays. Attribute each row to its completion
frame. A boundary can separate related markers. Counts are independent,
so never pair by position or add concurrent threads to get elapsed time.
Missing events yield no rows. Storage adds clock reads and up to two
markers per ordinary mip read. Keep this group identical across controls.


### Streaming job timing

In the same private user.env, include storage in LARP_RECORDER_FEATURES
with capture enabled as above. Rebuild the instrumented host and inspector.
The Mip read requests table and mip_read_steps JSON now include job setup
and drops, loads, and publication. Loads include the nested reads. Count
each job once, in the frame where it finishes.
Apply [compat-mip-jobs](../patches/recorder/first/compat-01d42d5/compat-mip-jobs/integration.patch)
after compat-mip-requests. The recorder-only tree goes from
44b3a1a99dcc8beaba679303794dc96b188af8de to
c968e776b663ef0ee37a5a32140ff19e3e2394e6. With shared tables,
98cd3d69bdd4e4071d9cecfedddbb80dfd309ac9 becomes
c5d291f8c3d271cd9a138fefc3e56ba25d4b5230. No shader or pipeline changes.

One mipjob event per completed residency update when storage is active.
A, B and C are nanoseconds for the initial pass including pool release,
the load pass including cached entries and nested reads, and final pool
accounting, queue transfer and sequence stamp. To locate a gap relative
to a job, subtract the three durations from the completion timestamp
after converting units. Allow for timestamp rounding and marker cost.
A job can start outside the capture or cross a frame boundary. Missing
markers cannot establish that the worker was idle.


### Split job gates

The optional [job gate probe](../patches/recorder/first/compat-01d42d5/compat-job-gates/integration.patch)
uses the existing submission group. In an isolated supported build set
LARP_REA_SCHED=1 and include submission in LARP_RECORDER_FEATURES in
user.env. Keep capture enabled. This enables split scheduling, so compare
against the same scheduler without timing. Do not use this to attribute
an unsplit frame. Rebuild the Rust inspector for old and new captures.

Apply the [mirror handoff](../patches/experiments/recorder-main/larpcity-70e4c926/source.patch)
to RecorderMain tree c5d291f8c3d271cd9a138fefc3e56ba25d4b5230 first.
Then apply the probe to 497c353310dd044c669a39cbacf635291e6849e8 to obtain
f659a941320b749cb5c753444a770060b6084e00. No cache identity change.
No extra locks or unsafe reads. Timing reuses the split state lock.
Three events per completed lighting part are emitted after releasing it.

Open **Worker jobs** on a slow frame or read worker_jobs in report.json.
Match batch, part and thread across frames. A is scheduler generation,
B is part (0 A1, 1 A2, 2 B, 3 C), C is wall microseconds. Jobgate
measures first eligibility to execution start. For A1 this starts at
scheduler reset before queue insertion. Jobentry measures entry into
the prerequisite check to execution start. Both end at the same start
timestamp and overlap. Jobrun ends at callback return and includes any
nested waits. Missing endpoints are unmeasured. Do not infer priority
inversion or a Windows wakeup from a long gate alone.

The initial 140-second probe recorded 8,223 complete four-part batches.
Frame 2339 took 47.299 ms. Batch 2241 part 0 began 31.814 ms after reset
and executed for 2.677 ms. Prior binding activity was observed on that
thread. The next parts began 10, 69 and 14 microseconds after eligibility.
The previous frame instead had a 7.025 ms eligible-to-start gap on A2.
Do not generalize one explanation to all stalls.


### Split queue timing

Apply the [queue probe](../patches/recorder/first/compat-01d42d5/compat-job-queue/integration.patch)
after the split job gates on f659a941320b749cb5c753444a770060b6084e00
to obtain 84df2bc6560a8bf8470154798582ee9b4b420d00. No cache changes.
Use the same isolated user.env settings (LARP_REA_SCHED=1 and submission
in LARP_RECORDER_FEATURES with capture enabled). Rebuild the Rust inspector.
Open Job queue on a frame or job_queue in JSON. Match generation and part
to Worker jobs. The seven A1 observations use execution start as timestamp.
They reuse protected queue views and emit after releasing the lock.

jobqueue measures first observation to selection in microseconds, a lower
bound since insertion can be earlier. jobpick measures selection to execution
in microseconds. Both overlap jobgate. jobahead and joborder count preceding
jobs before and after first reorder. jobpops counts intervening nonzero pops.
jobreserve counts remaining reserved pages. jobflags bits 1, 2, 4 and 8
mean producer batch view, ready, go flag in prefix through this job and
inside lookahead respectively. Missing observations are unmeasured.

The isolated probe saw 8,045 A1 jobs with zero reserved pages. Frame 8727
had 50 jobs ahead and 11.351 ms observed queue time. Selection cannot safely
bypass the reservation requirement. The presenting thread also spent 27.658 ms
between return and the next call. These markers cannot name its wake source.


### Native texture creation timing

The optional [texture call patch](../patches/recorder/first/compat-01d42d5/compat-texture-calls/integration.patch)
applies directly to RecorderMain c5d291f8c3d271cd9a138fefc3e56ba25d4b5230,
producing 6a8dc3b763ce3b99aa46573947a489847058e99c. No split scheduler
patches required. A resource source change changes the warm identity.
Prepare the matching manifest before benchmarking. Keep the original seed.

In the private fixture's user.env beside options.ini, enable capture and
select memory. An unset feature list or all includes it. For example

    LARP_HANDOFF_CAPTURE=./capture/raw/handoff.csv
    LARP_RECORDER_FEATURES=presentation,memory,wakes,bindphases

Rebuild the inspector. Check the recorder selection and capture location
in play.log, then look under Texture creation on a measured frame in
index.html and texture_calls in report.json. An empty array means no
reported calls ending in that interval. Verify the feature and completeness
before interpreting absence. Older captures cannot recover the durations.

Each attempt in the host texture creation path emits one event. texcommit
times CreateCommittedResource3, texalias and texpiece time CreatePlacedResource2
in the alias pool or texture heap. This does not cover all D3D12 allocations.
A is nanoseconds of CPU wall time, B is width above height (32 bits each).
C stores requested host flags in the high word, DXGI format in low bits
1–31 and successful driver return with a resource in bit zero. The alias
path may adjust flags for placement. Success does not guarantee subsequent
acceptance. Retries remain separate. End times use capture microseconds
in JSON. HTML shows milliseconds. Calls overlap parent binds and waits.
Do not add durations across workers to infer delay. No new unsafe blocks,
synchronization or changes to ownership. Disabled cost is a selection check
per creation attempt.

On the 140-second warm validation run the matching manifest loaded 83,658
entries. Of 452 committed calls ending in the gameplay scoring window,
51 on the signaling thread totaled 13.178 ms during frame 7651's 34.233 ms
nested wait. All 79 calls on this frame matched between JSON and HTML.
Frame 2059 took 75.215 ms with no overlapping recorded texture calls.
The worker signaling the 31.457 ms nested wait had repeated compute binds.
This distinguishes the bursts without attributing unmeasured work to the
driver. No event loss or errors, one indirect execution warning. No visible
corruption in sampled screenshots. Diagnostic only, not a baseline score.

### Graphics startup coverage probe

The optional [probe](../patches/experiments/recorder-main/compat-graphics-prime-probe/integration.patch)
applies after the material baseline 9e70b998f3ed8e90f436a84ff741e765336aae1f.
It produces tree 89f14f028f98d25655c52e25bff2a27c779b08bb and requires a new
pipeline manifest. This diagnostic extends the earlier compute probe.
For an isolated capture put these lines in user.env beside options.ini.
Use only one features line. Selecting all also includes psouse.

~~~ini
LARP_HANDOFF_CAPTURE=./capture/raw/handoff.csv
LARP_RECORDER_FEATURES=presentation,psouse,bindphases,wakes,submission,recording,shaders
~~~

Verify psouse in the selection log. For first calls of at least 100 microseconds
the probe emits psoprime (A is elapsed startup preparation ns including list
creation and close, zero means no successful prime, B indicates DIRECT) and
psokey when the published pipeline has a 32-digit hex cache key (A high and
B low 64 bits). C is the same pipeline as psouse. Match timestamp, thread
and native pipeline together. Wrapper history starts before the capture.
The HTML slow-call table and JSON slow_first_pipeline_calls show the key
and startup duration. An absent marker yields JSON null, distinct from zero.
Use --frame ID to include a frame below the automatic threshold.
Startup preparation records a private unsubmitted list. It does not prove
that the driver finished all work needed at gameplay time.

### Mip buffer acquisition

Apply [compat-mip-acquisition](../patches/recorder/first/compat-01d42d5/compat-mip-acquisition/integration.patch)
after compat-mip-jobs on c968e776b663ef0ee37a5a32140ff19e3e2394e6 for
119f0b0c889090958cb27568762dcaf3039dcdc4. Alternatively apply it once on
the benchmark tree efd307f0a0abc3c82cbbba3a6ebcab5b978ae270 for
fea58536e0936df291a10cbf4e3e316fba61368d. No shader changes. Verify the
warm manifest after changing binaries. Patch SHA-256
CD1ECE4C3DEC99FB3AF7B63144D244AC55F3CE8852105E602358FCF4E70C78D9.

In the isolated Series X user.env beside options.ini, for example:

~~~ini
LARP_HANDOFF_CAPTURE=./capture/raw/handoff.csv
LARP_HANDOFF_DELAY_MS=116000
LARP_HANDOFF_SECONDS=10
LARP_RECORDER_FEATURES=memory,storage,presentation,wakes
~~~

The capture remains opt-in. An omitted selector or all enables every group.
Memory adds one detail event per acquisition alongside the existing mip
total. The timestamp and thread identify the completion. Check the unique
run directory in play.log and the complete row for drops. Compare like
selectors. Cycle queries and extra events have overhead.

* mip A is requested bytes, B is calling thread cycle delta (zero means
  unavailable, including older captures), C is total wall microseconds.
* mipfresh, mipbusy and mipreuse store requested bytes, lookup nanoseconds,
  and operation nanoseconds. Reuse clears only the requested prefix. Fresh
  means no fitting buffer. Busy means the nonblocking lock was unavailable.
  Both allocation paths request zeroed memory. Physical page commitment
  can be deferred. These paths do not isolate kernel zeroing.
* Inspect Mip read requests or mip_read_steps in report.json and follow the
  thread to its size and cycle evidence. Lookup and operation overlap the
  parent mip duration. Never add them to it. Thread cycles are a work
  counter, not scheduled time. Use scheduler evidence to identify a switch
  or a wake. Keep waits crossing a Present boundary intact.
