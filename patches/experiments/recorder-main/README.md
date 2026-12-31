# Independent RecorderMain experiments

Neither patch is in the default stack. Start each experiment from a fresh
RecorderMain tree following [the recorder guide](../../../docs/Recorder.md).
The upstream revision is [01d42d5](https://git.larpcity.xyz/larpcity/larp/commit/01d42d501e2310af5358f2f4069841a8da525b05).
Verify the staged source with `git write-tree` before applying exactly one patch.

| Variant | Git tree after staging | Focus |
| --- | --- | --- |
| RecorderMain | ea358b217efc2bccdfdb56046d177e74e6f5b72f | Control |
| compat-material | ee7a21eabe9af6360d768a20a27365c54f4cd209 | 64 address shards, exact-address waits |
| compat-pso | 3ab452a7ddfac2ab790239c3887b2476b355ca4d | Up to four later states per previously drawn pixel program and 256 candidates in total |

From the staged source tree, set `$patch` to the absolute path of the chosen
variant's `integration.patch`. Skip patch application for the control.

```powershell
git apply --check --index $patch
git apply --index $patch
git write-tree
cargo build --locked --release -p larp --bin larp
```

Run the relevant regression filter in the same source directory.

```powershell
cargo test --locked -p larp --bin larp -- heap_events::tests
cargo test --locked -p larp-gpu --lib -- sibling_residency card_ceiling drawn_pipeline_residency commit_guard
```

The material patch keeps the original fence, publication lifetime and exact
predicate. Lock IDs 1 through 64 distinguish shards. The bind-while-setting
counter now reflects activity in the bind's shard. The PSO patch shares no
render state. Its prediction depends on catalog order and leaves preload,
card and commit safeguards in place. It changes the warm manifest identity.
Warm it separately and retain only the matching generated manifest when
restoring the common seed. Never relabel a manifest or copy learned draw
history from a measured run.

## Initial warm screen

One run per variant, scored from 3 to 140 seconds after DLSS initialization.
Use isolated copies of the same saves, shader and pipeline seed, draw history,
driver cache and scripted input. Keep recorder groups enabled, 4K DLSS
Performance preset M, SDR, 60 FPS limit, FG and DirectX debug off.

| Metric | Control | Material | PSO |
| --- | ---: | ---: | ---: |
| World entry ms | 522.25 | 583.46 | 539.87 |
| Frames above 35 / 40 / 50 ms | 18 / 13 / 4 | 16 / 6 / 3 | 13 / 6 / 3 |
| Mean FPS | 56.16 | 56.63 | 57.13 |
| P95 / P99 ms | 22.56 / 28.55 | 22.00 / 27.23 | 21.89 / 27.30 |
| Worst ms | 111.38 | 69.86 | 65.73 |
| Contended lock events | 54,203 | 703 | 58,984 |
| Aggregate lock acquisition ms | 100.19 | 0.68 | 82.63 |
| Resident graphics PSOs | 2,581 | 2,581 | 2,748 |
| In-play blob loads / fresh compiles | 11 / 7 | 6 / 3 | 5 / 3 |

Worker times overlap. The number of compilation requests varied, including
in the material-only run. Confirm with reversed order before promotion.
Exclude the PSO manifest-building pass and the incomplete launcher attempt.

## Follow-up screening

Replay both patches on RecorderMain for the combined tree
`faaaa2f7f82dbcfa87729ca5b4b3e84b68f55c13`. The next clean control used the
original executable. For FIFO use only the control or material build and
temporarily add `LARP_SUBMIT_AHEAD=1` to the isolated fixture's user.env.
This also disables early prefix submission. Restore the file after the run.
The following measurements exclude world entry and use the same 3–140 s window.

| Metric | Both patches | Clean control | FIFO | FIFO + material |
| --- | ---: | ---: | ---: | ---: |
| Frames over 35 / 40 / 50 ms | 19 / 7 / 2 | 11 / 6 / 2 | 20 / 5 / 1 | 22 / 10 / 5 |
| Excess over 35 ms | 99.40 | 97.53 | 106.41 | 177.96 |
| P95 / P99 ms | 22.54 / 28.22 | 21.52 / 26.24 | 21.95 / 27.13 | 22.21 / 28.36 |
| Slowest 1% / 0.1% FPS | 30.56 / 21.96 | 32.21 / 21.41 | 30.81 / 21.72 | 29.39 / 19.36 |
| Worst ms | 61.79 | 67.05 | 69.94 | 62.43 |
| Intervals in 54–60 FPS band | 43.48% | 47.13% | 44.99% | 46.71% |
| Slow frame near 15.9 s, ms | 61.79 | 67.05 | 46.98 | 53.73 |
| Over 35 ms from 90–140 s | 16 | 9 | 16 | 17 |

Keep these experiments out of the default stack. The two controls alone
varied from 18 to 11 frames over 35 ms. The later control beats both
combinations on that count and 1% lows. This is a screen, not a reversed
replication of either individual patch. Investigate the signaling workers
during the late cluster. Across the seven warm runs, 92 of 97 late slow
frames had wait as the largest title span. The maximum DXGI time in those
frames was 0.679 ms. A wait alone does not identify the work behind it.

### Idle mip buffer clearing screen

RecorderMain, same warm seed, 4K DLSS Performance, FG off, 3–140 seconds.
The earlier control was from the prior series. These are screening runs.

| Metric | Earlier control | recycleonly | Fresh control | Repeat recycleonly |
| --- | ---: | ---: | ---: | ---: |
| Frames over 35 / 40 / 50 ms | 11 / 6 / 2 | 10 / 4 / 2 | 18 / 5 / 3 | 16 / 5 / 3 |
| Excess over 35 ms | 97.53 | 78.06 | 136.74 | 123.30 |
| Worst gameplay ms | 67.05 | 57.02 | 79.56 | 73.31 |
| FPS | 57.46 | 57.03 | 56.79 | 56.99 |
| Slowest 1% / 0.1% FPS | 32.21 / 21.41 | 31.96 / 22.38 | 30.69 / 20.10 | 31.04 / 20.38 |
| P95 / P99 ms | 21.52 / 26.24 | 21.71 / 26.36 | 22.03 / 27.49 | 21.67 / 26.92 |
| Entry ms, separate | 520 | 573 | 534 | 577 |

Keep b55b7bd experimental. In seconds 90–140 only 37/1133 and 23/1127
requests above 704 KiB received pre-cleared buffers. Total recorded time
across all sizes in the four runs was 199.89, 201.52, 213.32 and 208.20 ms.
These are sums across threads. The repeat had 541 memory samples across
the scored route. Low available RAM alone cannot establish paging.

### Material shards plus idle pool (shardpool)

Replay compat-material then compat-recycleonly directly on RecorderMain.
Six heap tests and six pool tests passed, including the opt-in burst test.
Same scoring window as above. Compared with the fresh control, contended
acquisitions fell from 59,742 to 751 and their aggregate acquisition cost
from 80.674 to 0.347 ms. Acquisition time overlaps across workers.

| Metric | Fresh control | Combined |
| --- | ---: | ---: |
| Over 35 / 40 / 50 ms | 18 / 5 / 3 | 16 / 7 / 3 |
| Excess over 35 ms | 136.74 | 319.20 |
| Over 35 ms from 90–140 s | 13 | 10 |
| Average FPS | 56.79 | 56.99 |
| Slowest 1% / 0.1% FPS | 30.69 / 20.10 | 28.95 / 13.78 |
| P95 / P99 ms | 22.03 / 27.49 | 21.64 / 26.55 |
| Worst gameplay ms | 79.56 | 253.02 |
| In 54–60 FPS band | 44.58% | 46.34% |
| World entry ms | 534 | 525 |

Do not promote. The 9.059 s frame is gameplay. A 229.598 ms title
wait overlapped the graphics worker waiting 229.242 ms on a second
semaphore. Its sender had waited 234.293 ms for an event. The worker
that signaled that event was itself released by another worker after
232.183 ms. Twenty samples of that last worker in seconds 8.8–9.0
landed on one vector store. The recorder cannot distinguish instruction
retries from repeated visits. Do not infer paging or patch causality.
Retain the earlier material-only result for a separate reversed comparison.

### Material-only reversed pair

Retain compat-material as the working RecorderMain candidate for subsequent
isolated tests. Keep the standalone control for comparisons. No mip change.
The second pair ran material first, control second. The two pairs together
reduced frames over 35 ms from 35 to 27 (22.9%). Neither meets the FPS
low targets. These are short runs on RecorderMain, not a release validation.

| Metric | Control second | Material first |
| --- | ---: | ---: |
| Over 35 / 40 / 50 ms | 17 / 6 / 2 | 11 / 4 / 1 |
| Excess over 35 ms | 103.38 | 70.83 |
| Over 35 ms from 90–140 s | 14 | 8 |
| Worst gameplay ms | 66.87 | 55.92 |
| Mean FPS | 57.46 | 57.32 |
| Slowest 1% / 0.1% FPS | 31.12 / 21.53 | 32.08 / 23.02 |
| P95 / P99 ms | 21.51 / 27.12 | 21.40 / 26.44 |
| In 54–60 FPS band | 47.58% | 46.26% |
| Contended acquisitions | 65,263 | 832 |
| Aggregate contended acquisition ms | 99.664 | 0.313 |
| World entry ms, separate | 575 | 545 |

The offline inspector found 22/22 sender samples at one location in the
full clipped overlap of the earlier combined stall. The narrower 8.8–9.0 s
window counted 20. No sample there coincided with the 70 late slow frames
in reference, poolcontrol, reversecontrol, material, recyclerepeat and
shardpool. Keep that single incident separate from recurring late stalls.

### Placement diagnostics on the material build

One warm screen per alternative using the same material-only executable
and seed. The baseline is the material-first run above.

| Metric | Default | Background efficient | Free cores |
| --- | ---: | ---: | ---: |
| Over 35 / 40 / 50 ms | 11 / 4 / 1 | 15 / 8 / 2 | 21 / 5 / 2 |
| Over 35 ms from 90–140 s | 8 | 10 | 15 |
| Excess over 35 ms | 70.83 | 122.66 | 106.37 |
| Mean FPS | 57.32 | 56.96 | 56.71 |
| Slowest 1% / 0.1% FPS | 32.08 / 23.02 | 31.08 / 20.84 | 30.22 / 21.74 |
| P95 / P99 ms | 21.40 / 26.44 | 21.85 / 27.08 | 22.30 / 27.90 |
| Worst gameplay ms | 55.92 | 54.68 | 61.38 |
| World entry ms, separate | 545 | 552 | 547 |

Neither LARP_BACKGROUND_EFFICIENT=1 nor LARP_CORES=free merits promotion.
Each was applied alone and removed. A sampled atomic retry loop remained
visible during late spikes with both policies. Address clustering cannot
identify the owners or establish that these workers delayed presentation.

### Background arena collection on top of material sharding

Keep compat-collect in the isolated experiment. Apply after compat-material.
Same warm seed and instrumentation, 4K DLSS Performance, FG off, 60 FPS cap.
Score seconds 3 through 140. Run order was candidate then control, then reversed.

| Metric | Control 1 | Collect 1 | Control 2 | Collect 2 |
| --- | ---: | ---: | ---: | ---: |
| Over 35 / 40 / 50 ms | 19 / 9 / 1 | 14 / 8 / 2 | 16 / 6 / 3 | 13 / 6 / 2 |
| Over 35 ms after 90 s | 10 | 10 | 15 | 8 |
| Average FPS | 56.90 | 57.55 | 57.24 | 57.15 |
| Slowest 1% / 0.1% FPS | 30.95 / 22.00 | 31.99 / 21.88 | 31.97 / 20.71 | 31.77 / 22.01 |
| P95 / P99 ms | 21.94 / 27.17 | 21.48 / 25.88 | 21.55 / 25.90 | 21.68 / 26.66 |
| Worst ms | 50.21 | 61.34 | 69.71 | 56.17 |
| Entry ms, separate | 533.34 | 566.22 | 539.83 | 564.00 |
| Title decommit samples | 57 | 0 | 61 | 1 |

Over 35 ms fell 35 to 27 across both pairs. Over 50 ms stayed at four.
Entry worsened on both runs. Collection worker decommit samples were 181
and 154. Sampling cannot measure time saved. Reject the separate reset
experiment (28 / 16 / 10 and higher committed memory).

Control 2 frame 7773 shows the last sender sampled in the display driver
with a SetPipelineState caller 266 microseconds before signaling. A different
thread loaded a pipeline concurrently. Neither fact measures bind duration.
Next isolate first versus repeated binds and match pipeline identity.

### Diagnostic overlay for first-bind stalls

Apply compat-bindtimed to RecorderMain for tree
`40e36356d5be3f848535eb14f0bb16f4df191d6d`. The measured configuration
also applies compat-material and compat-collect for tree
`2ec920641b9d49dc5bf11cae32863fb146c698db`. This restores the
[standalone recorder draw hooks](../../recorder/compat-standalone/integration.patch)
around the newer FirstBind guard. Use the [recorder guide](../../../docs/Recorder.md#recordermain-first-bind-diagnostics).
Timing all bind phases adds clock reads and per-wrapper counter updates.
Use equivalent instrumentation on both sides for any performance claim.
Rendering policy is unchanged. This source overlay changed the warm manifest identity. Exclude the first run and verify a matching warm manifest before scoring.

### Readback experiment, 2026-12-30

The earlier background-off screen was rejected. After warmup it counted
17/7/3 frames over 35/40/50 ms against 10/7/2 with defaults. Both averaged
57.08 FPS. Background defaults were restored for the next series.

[Colour-ramp snapshot](compat-rampshot/README.md) against the same
quiettitle, bindtimed, material and collect control. Matched warm seed,
4K DLSS Performance, FG off, 60 FPS limit, 3–140 s after initialization.
World entry measured separately. Rows in execution order, durations in ms.

| Run | Entry | >35/40/50 | FPS | 1%/0.1% lows | P95/P99 | Worst | Worst 125–126 s |
|---|---:|---:|---:|---:|---:|---:|---:|
| Control A | 561.11 | 16/8/4 | 56.54 | 30.60/20.09 | 22.33/27.08 | 58.36 | 50.94 |
| Snapshot A | 602.23 | 14/6/1 | 57.23 | 31.47/22.57 | 21.93/27.26 | 50.11 | 35.40 |
| Snapshot B | 507.76 | 14/5/2 | 56.56 | 31.02/21.89 | 22.24/27.35 | 60.50 | 31.58 |
| Control B | 503.93 | 13/10/5 | 56.64 | 30.61/19.56 | 22.42/27.07 | 63.57 | 52.54 |

Both controls sampled the signaling worker in ramp_address, level_image,
Host::read_now and lock_contended at about 125.4 s (frames 7995 and 8013).
Both patched runs logged placement snapshot use. The route peak in that
second decreased both times. Total time above the 35 ms allowance fell
from 284.91 to 182.52 ms. Counts fell only 29 to 28 and reversed direction
in pair B. Keep for combination testing, outside the accepted baseline.
A separate 60.50 ms frame persisted before the ramp in snapshot B.

### Cache and translation diagnostics

All runs used 4K DLSS Performance with FG and DirectX debug off, a 60 FPS
cap and the same scripted route. Score 3–140 s, entry separate. Each row
is a diagnostic observation. Do not combine unlike seeds or recorder groups.

| Mode | Entry ms | FPS | 1% / 0.1% | P95 / P99 ms | >35/40/50 ms | Worst ms |
|---|---:|---:|---:|---:|---:|---:|
| slotidleA, original history | 522.28 | 56.32 | 28.98 / 17.48 | 22.71 / 28.29 | 20/10/5 | 72.94 |
| Same executable, learned history | 549.18 | 56.71 | 30.75 / 21.68 | 22.22 / 27.28 | 13/6/3 | 56.69 |
| quiettitleB, timed control | 503.93 | 56.64 | 30.61 / 19.56 | 22.42 / 27.07 | 13/10/5 | 63.57 |
| Same control, forced workers | 521.28 | 57.64 | 23.17 / 5.71 | 20.42 / 24.35 | 13/9/5 | 1007.93 |
| Same control, reduced recorder | 553.84 | 57.14 | 31.27 / 19.60 | 21.72 / 26.24 | 16/6/3 | 82.78 |

Using only the previous run's 18 additional drawn keys increased startup
resident graphics from 2612 to 2623. Two creation jobs overlapping the
119.68 and 120.20 s spikes did not recur. In-play pipeline jobs fell
from 18 to 11. The 121 s peak persisted (56.41 to 54.35 ms).

Reject forced LARP_DEFER_LISTS=1. A 979 ms semaphore wait coincided with
12 blocked samples in mips::view_of. A releasing worker showed 134 samples
on a single registry node load under mips::free over 911 ms. Physical load
was 98%. The samples do not distinguish a page fault from other delays.
The System log showed no warnings or errors during the three-minute window.

Reduced recording omitted recording, pipelinebind, bindphases, dispatchsample
and psouse. The peak near 121 s remained. A worker creating a pipeline
for 11.22 ms signaled a 26.77 ms wait. Different work across runs prevents
isolating instrumentation overhead. Restore the complete recorder for tests.


### Upload and timer screens on the same executable

[Upstream options](https://git.larpcity.xyz/larpcity/larp/src/commit/01d42d501e2310af5358f2f4069841a8da525b05/docs/environment-variables.md).
Use the instrumented control tree 76ab3db4fe9170698269e60fe07fd8fecfe9c99d,
presentation and dispatchsample groups, 4K DLSS Performance, 60 cap and FG off.
Restore the same warm seed and add only the indicated setting to the isolated
user.env for each pass. All four loaded 83,659 entries, 4,083 resident
graphics pipelines and 6,765 blobs. Same executable SHA-256
809d955a53e4cb2a07b495742b27ef15f9c1ef49b3582ae99fece6a471c8bcaf.
Measure base intervals from 3 to 140 s. Entry is the first log window
maximum after initialization. Late jitter is P95 of absolute differences
between consecutive intervals within 90–140 s. Times in ms.

| Metric | Control | LARP_FEED_DIRECT=auto | LARP_SKIP_WRITEBACK=1 | LARP_FRAME_WAITABLE_TIMER=1 |
|---|---:|---:|---:|---:|
| Entry | 474.6 | 508.2 | 472.3 | 504.8 |
| Over 35/40/50 | 7/3/2 | 9/6/2 | 9/5/1 | 7/2/1 |
| Excess above 35 | 53.907 | 95.184 | 54.598 | 41.909 |
| Peak at 16 / 121 s | 51.440/53.737 | 45.336/68.646 | 43.797/53.215 | 48.089/54.661 |
| FPS | 58.29 | 58.27 | 58.09 | 57.86 |
| 1% / 0.1% FPS | 35.18/24.19 | 33.82/21.38 | 34.33/24.03 | 34.49/24.89 |
| P95 / P99 | 20.19/24.68 | 20.25/24.55 | 20.52/24.23 | 20.91/25.04 |
| Late jitter | 4.179 | 4.490 | 4.310 | 4.553 |
| In 54–60 band (%) | 47.63 | 47.32 | 45.75 | 45.76 |

In an earlier detailed capture (feedlockC), the presenting thread waited
21.068 and 22.956 ms near 16 and 121 s. Closely preceding signals on
the respective semaphore handles came from the same intermediary.
That thread waited 19.670 and 18.999 ms on a semaphore released by
title-main. Its own waits for a worker event overlapped these times.
Include the previous frame ID when matching the interval by timestamp.
These are candidate wake chains. The timing does not uniquely identify
which waiter consumed a release. Do not sum nested waits.

The direct feed log confirmed CPU-mapped card memory, bypassing queued
announcements. The late peak persisted. The write-back guard confirmed
left_out=true. The waitable timer logged initialization. None reduced
the overall number over 35 ms in the initial screen. No default change
or reversed confirmation. Keep separate from full recorder captures.
