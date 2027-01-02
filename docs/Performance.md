# Selected performance patches

## Fork baseline and isolated trials

Run `./Build.ps1 -Series RecorderDilihThanontos -Output ./build/baseline` with a fresh directory.
The regular 16-program fork applies DirectStorage #6756, title view lookup #1260 and the local
packed-index lease after recorder timing. Use `-PerformanceTrial pre-6756` for the original control,
`-PerformanceTrial 6756` for DirectStorage alone, `-PerformanceTrial 1260` for both upstream changes
or `-PerformanceTrial packed-index-lease` for the tested baseline. The native translation pilot remains isolated.

The [trial manifest](../configuration/performance-trials.json) checks the original patch hashes and
resulting trees. Match the full catalogue, command-line warmup, independent copies of the same warm seed,
input route, graphics settings and recorder state. These promotions include mixed comparisons.
The improvement target remains unconfirmed.

[DirectStorage #6756](https://github.com/larpcity/larp/pull/6756) reuses separate read and inflate buffers.
Each worker retains at most 4 MiB per slot. Larger requests bypass retention. The existing mip reserve and
asset selection are unchanged. No new configuration or shader cache change is expected.

[Title view lookup #1260](https://github.com/larpcity/larp/pull/1260) makes cached reads lock-free, indexes
aliases per view and avoids release-mode tracking work in safecopy. Check concurrent publication and randomized
equivalence before measuring the unchanged route. No cache or configuration change is required.

The [local packed-index change](../configuration/performance-trials.json) adapts the lease from
[#6285](https://github.com/larpcity/larp/pull/6285) to the packed reader. Only an unwritten live streaming
piece with a valid generation and extent can take the bounded copy path. The mapping guard precedes the
piece lock. Ordinary addresses and reads above 4 KiB retain the original path. No new runtime setting,
shader change or cache reset is required. See [recorder measurements](Recorder.md#packed-index-reads).

In the matched diagnostic window the recurring frame spent 5.40 ms then 0.27 ms reading packed indices.
The full window fell from 263.8 to 69.1 ms summed across workers. In a separate recorder-off pair, frames
above 35 ms increased from 8 to 14 and worst frame decreased from 58.98 to 56.34 ms. Retained by request
for its local improvement. Check contention before attributing any change in overall pacing to this patch.

## Main with recorder and DILIH

Run `./Build.ps1 -Series RecorderDilihPerformance -SourceOnly -Output build/performance` in a fresh directory. [The ordered manifest](../configuration/production-main.json) starts at DILIH tree `596c7a4fe65f1e1ce00e637f4f2d4f8c4e19cfe0`. The expected final tree is `a985de5129f277e66164b06fe8c43b70413e4cd7`. The entry point checks every patch hash and tree in this series. Use `RecorderDilihPreview` for the same stack before these eleven patches. See [validation](Validation.md) for clean acceptance and incremental development checks.

[Main cc19ff33](https://github.com/larpcity/larp/commit/cc19ff33895831cb36d55e4f6ad0d1db10a66774) already provides live RT arrays ([#768](https://github.com/larpcity/larp/pull/768)), shared resource retention ([#6124](https://github.com/larpcity/larp/pull/6124)) and allocation before the mip lock ([#6276](https://github.com/larpcity/larp/pull/6276)). The integrated source retains them. Keep their archived patches for historical replay only.

1. Reuse CPU mip read slots and enable the reserve using the current switch parser. To disable it, set `LARP_MIP_READ_RESERVE=0` in the fixture's `user.env` before startup. The 174 slots total 95.125 MiB excluding allocator overhead. Storage holds and detiling retain ownership. Only the final release returns a slot for full zeroing. Padding remains outside the requested range. Misses use ordinary allocation. The worker trims idle slots after five seconds without demand or below 2 GiB available RAM. Check memory pressure, worker bandwidth, stale pixels and delayed reads during validation. Keep the same reserve policy for recorder comparisons.
2. Prepare fresh 64 KiB direct object uploads on eligible native NVIDIA systems with at least 12 GiB budget. Expose the existing counter to the internal upload report in a separate compatibility patch. Add bounded first-sweep overflow separately. Keep ordinary zeroed allocations and fallback copies intact.
3. Bind retained compute pipelines on NVIDIA maker workers before world entry without submitting their command lists.
4. Keep eligible RGBA8 colour ramps under a separate 32 MiB retention budget. Resource object creation invalidates the snapshot. Other readers retain the original path.
5. Use only [#1780](https://github.com/larpcity/larp/pull/1780) RT preparation. Preserve the existing descriptor epochs and scratch ownership.
6. Apply the [#6659 review diff](https://github.com/larpcity/larp/pull/6659#issuecomment-7690942038) directly. Main already has the pager behavior. Exclude only the exact runtime wait policy from blob settings. The manifest fingerprints its own source, so allow an initial refresh. Changing `LARP_REFUSAL_PARK` alone should then reuse it. Parking remains opt-in.

For new main ports, keep original files intact, add standalone adaptations in their respective `compat-main` directories and record SHA-256 and predecessor order in the main manifest. Verify source replay before measuring. Source replay alone establishes no frame-time improvement.

## Historical v1.3.1 baseline

Run `./Build.ps1 -Series Baseline -SourceOnly -Output build/baseline` from a clean output path. The [DILIH and recorder stage](Dilih.md) must match before applying any performance patch. [Apply-Recorder.ps1](../scripts/Apply-Recorder.ps1) verifies each tree.

1. Fresh object uploads with matching startup context, then the first upload sweep.
2. Persistent live tables from [#768](https://github.com/larpcity/larp/pull/768) and shared buffer retention from [#6124](https://github.com/larpcity/larp/pull/6124).
3. Mip allocation outside the lock from [#6276](https://github.com/larpcity/larp/pull/6276), then the bounded mip reserve.
4. Colour ramp snapshots and compute priming.
5. The [#1780](https://github.com/larpcity/larp/pull/1780) preparation subset only. Descriptor epoch changes remain excluded.

Expected tree `f51a79d9539a2f003d18ab2eedf9e9397ed6aaa3`. Compare with `git -C build/baseline/source write-tree`. The [README](../README.md#optional-flight-recorder) covers individual controls and historical measurements. A matching tree proves source replay, not frame pacing.
## Promoting an experiment

Move the original and its matching `compat-*` directory together under [patches/prod](../patches/prod). For a PR use `<source>-<PR>/<full-PR-head-SHA>/`. For a change without a PR use `<full-commit-SHA>/` from the source commit or the local commit that first added the patch. Keep each original byte-identical. The source label identifies the repository at capture time. For [#6276](https://github.com/larpcity/larp/pull/6276) the PR head was `f486899a736a308f4f26eaf7739c4facb4f6bb2b` and the exported patch names `d5b5b22575222cdbe7d023258f50bb2151a3e250`.

Register the patch stem, source, revision, optional PR, relative adapter and SHA-256 values in [production.json](../configuration/production.json). Update the ordered calls and expected trees in [Apply-Recorder.ps1](../scripts/Apply-Recorder.ps1). The adapter is a complete replacement for the original at replay time. The historical upload path uses the original fresh-object patch. Run the baseline command above and check the legacy replay before pushing. Promotion changes storage only, so every existing tree must still match.

## Startup defaults

The [startup policy](../patches/prod/02fbf64c6d20cd14183c99cc90f5002267400555/compat-main/startup-defaults.patch) applies after #6659. With no overrides the executable warms the full known catalog and disables location-based deferral. Explicit `LARP_CHUNKS=1` and `LARP_WARM=used` restore the earlier policy. The memory guard, cache format and shader code are unchanged. Longer cold starts are expected. See [package settings](Dilih.md) for the separate offline precompile hook.

## Offline quad masks

The [offline fallback](../patches/prod/2fcb1862a4c48b2874bb1eb264f4fc307dfd1710/compat-main/offline-quad-fallback.patch) follows the runtime rule in [Shader::quad_translated](https://github.com/larpcity/larp/blob/cc19ff33895831cb36d55e4f6ad0d1db10a66774/crates/larp-gpu/src/pipeline.rs). A replacement pixel program draws the whole primitive when a quad mask is requested. Its separate masked variant has no blob. Both offline compilation and the repeat inventory check accept that case only. Each base pipeline still needs its own successful compile and cached blob. Missing translations, ordinary quad failures and synthesized pixel stages remain subject to normal checks. No changes to rendering, cache format or launch switches.

## Reserve provenance

[50c0eea](../patches/prod/50c0eea65a895bf3dac35966a0c772f56150c24e/mip-reserve-slots.patch) introduced the worker and slots as diagnostic experiment 15, following [Legend’s ownership approach](https://github.com/fixafail/Legend/commit/ef1bfef59dc86a151f11b2dd05fe45f346fc1965). The later fce7c59 patch changes the default only. The [slots adaptation](../patches/prod/50c0eea65a895bf3dac35966a0c772f56150c24e/compat-standalone/slots.patch) keeps the worker, lifetime tests and ready events together. It applies to 3b7c9d2b on the historical DILIH tree, reproducing the [archived combined patch](../patches/legacy/recorder-combined/integration.patch) exactly. Neither standalone main series applies this adaptation. Keep the same allocator on both sides of a recorder overhead comparison.

## Isolated release trial

Use `-PerformanceTrial pick-release` to reproduce the [local experiment](../patches/experiments/pick-release/01-drop-after-picks.patch).
It remains outside the baseline. In a late capture, a recording worker signaled an event after a
32.95 ms wait on the coordinating thread. Three samples on that worker over 19.4 ms showed the
driver below a shadow destructor in heap catch-up. Samples cannot establish continuous duration.

Catch-up moves displaced slot references into a temporary vector until the picks lock is free.
Existing lists and snapshots retain their references. Strong counts only select offload candidates.
The bounded [release worker](https://github.com/larpcity/larp/pull/6195) charges the combined shadow
lengths and falls back inline after unlock. This is separate from [idle shadow retirement](https://github.com/larpcity/larp/pull/6291).
Costs include transient references, vector growth and an ownership check per displaced copy.
No new unsafe code, settings or cache changes. Independent replay and 17 targeted tests passed.

One warm 4K Performance screen per configuration, recording and frame generation off, seconds 3–140.
Entry is separate. The decoder comparison used the baseline executable with `LARP_INFLATE=fast` only.

| Metric | Packed-index baseline | Alternative decoder | Deferred release |
| --- | ---: | ---: | ---: |
| Entry (ms) | 407.70 | 368.47 | 389.24 |
| Frames over 35 / 40 / 50 ms | 14 / 5 / 1 | 12 / 8 / 2 | 12 / 7 / 3 |
| Worst frame (ms) | 56.34 | 59.81 | 70.38 |
| P95 / P99 (ms) | 21.51 / 25.54 | 21.72 / 26.18 | 21.98 / 26.25 |
| 1% / 0.1% lows (FPS) | 32.34 / 22.57 | 31.78 / 21.56 | 31.58 / 20.37 |

Both screens had more frames over 40 and 50 ms. Neither advanced to reverse-order validation.
The late spike near 121 seconds remained in all three runs. A single screen cannot establish causality.

## Releasing replaced view buffers outside the picks lock

Use `-Series RecorderDilihThanontos -PerformanceTrial view-release` to reproduce the
[isolated trial](../patches/experiments/view-release/01-release-buffer.patch).
This local change uses the bounded release worker from [#6195](https://github.com/larpcity/larp/pull/6195)
and the batching precedent in [#6291](https://github.com/larpcity/larp/pull/6291).
It is independent of `pick-release`. Keep the packed-index baseline as the control.

When a replaced view appears to hold the last copy, the pass can keep one extra
COM reference to its buffer. Shadow accounting and the original drop stay in place.
The reference count is an optimization hint. The old buffer still has an owner
during the clone. The pass leaves slab, stock, line-backed, uploaded and unknown-size
buffers alone. It caps the batch at 256 references and 16 MiB of rounded buffer
width. The existing reaper can reject work and drop it inline after the lock.
There is no new runtime setting, unsafe code or shader or pipeline cache change.

### Short warm-cache screen

Two matched pairs ran in opposite order with the recorder off. Each used the
same seed, 4K DLSS Performance, frame generation off and a 60 FPS cap.
Count individual base frames from 3 to 140 seconds after DLSS initialization.

| Metric | Control 1 | Trial 1 | Trial 2 | Control 2 |
| --- | ---: | ---: | ---: | ---: |
| World entry (ms) | 358.918 | 417.187 | 410.666 | 537.117 |
| Frames over 35 / 40 / 50 ms | 13 / 10 / 2 | 12 / 7 / 2 | 12 / 5 / 1 | 15 / 8 / 2 |
| Typical / average FPS | 59.72 / 57.66 | 59.69 / 57.61 | 59.71 / 57.59 | 59.70 / 57.57 |
| 1% / 0.1% lows (FPS) | 32.62 / 21.06 | 33.38 / 21.46 | 32.68 / 22.42 | 33.23 / 21.68 |
| P95 / P99 (ms) | 20.94 / 24.86 | 21.03 / 24.51 | 20.96 / 25.15 | 21.06 / 25.09 |
| Worst gameplay frame (ms) | 55.46 | 62.96 | 53.86 | 58.16 |

The total fell from 28 to 24 frames over 35 ms and from 18 to 12 over 40 ms.
Worst-frame and 1% low changes differed in direction across the pairs. The spike
near 121 seconds persisted in every run. This qualifies for further evaluation.
The short screen does not establish a five-minute gain.

The tested tree was `a3bc3c20fda17ab2cfc7965bab24cf55e3ba8315`.
The current replay also includes the sampler logging correction in
`10-sampler-log.patch`. Recording was disabled for both pairs.

## Demand-zero pages for large mip read misses

Use `-Series RecorderDilihThanontos -PerformanceTrial mip-pages` for the
[isolated patch](../patches/experiments/mip-pages/01-demand-zero.patch).
[Upstream #6276](https://github.com/larpcity/larp/pull/6276) moves allocation
out of the lock. The requester still pays for touching every page when the
allocator needs to clear reused memory. One captured burst requested 306 MiB
in 1,218 reads. The existing 96 MiB reserve supplied 174 of those reads.

Keep the reserve first. On a miss of at least 512 KiB, try a fresh private
Windows allocation. Commit charges still apply. First touch can move work
to storage workers, so check adjacent frames as well as the original spike.
The last reference releases the entire mapping. Smaller misses and allocation
failures use the existing zeroed heap path. No launch or cache changes.

With the recorder off, the slowest frame from 12.6 to 13.3 seconds took
31.36 ms in one trial versus 51.35 and 56.22 ms in two earlier controls.
The 121-second hitch remained at 55.22 ms. Repeatability is unconfirmed.
The tested tree was `729721e58b5a8c898ef50b2b4cf1baea73884508` before
the sampler logging correction. The patch is experimental.

## RecorderMain benchmark baseline — bounded mesh neighbors

Use a clean disposable checkout at [01d42d5](https://git.larpcity.xyz/larpcity/larp/commit/01d42d501e2310af5358f2f4069841a8da525b05).
Run `pwsh -File scripts/Apply-RecorderMainBenchmark.ps1 -Source <checkout> -NeighborControl` for this historical control.
This stages the recorder, the measured control stack and the [neighbor change](../patches/prod/a27b890d25da071bfd8a0d927312eb793e2d4a67/compat-nearby/integration.patch).
It verifies the SHA-256 hashes and intermediate trees in recorder-main.json
and production.json. The control tree is 18b0cddb0a271682a8ff2da0e8ce7df901e2ca5b.
This is an isolated performance baseline only. Do not substitute it for the
recorder-only series or apply it to a live package.

Merge configuration/recorder-main-benchmark.env into the fixture user.env once.
Keep the fixture-specific input path and a unique capture directory. Both arms used
LARP_LISTS_IN_AIR=auto, 4K DLSS Performance preset M, 60 cap, Reflex on, SDR,
FG, sharpening, RT clarity, DirectX debug and DRED off. Record frame times with
presentation,submission,shaders,gpu,dispatchsample,rtprep,rtbuild for 141 seconds.
Reset from identical warm seed copies. Prime each build's manifest separately
because the pipeline source fingerprint changes. Score 3–140 seconds after DLSS.

| Metric | Direct A | Neighbor A | Neighbor B | Direct B |
| --- | ---: | ---: | ---: | ---: |
| World entry ms | 528.2 | 543.6 | 560.4 | 556.6 |
| Over 35 / 40 / 50 ms | 11/5/3 | 9/4/3 | 6/4/2 | 11/6/3 |
| Mean FPS | 57.49 | 57.38 | 57.58 | 57.50 |
| 1% / 0.1% low FPS | 33.16/22.21 | 32.92/21.96 | 33.84/23.81 | 32.78/21.27 |
| P95 / P99 ms | 21.02/25.09 | 21.28/25.58 | 21.19/25.07 | 21.11/25.61 |
| Worst ms | 55.521 | 61.121 | 52.365 | 57.163 |
| Excess over 35 ms | 82.155 | 84.744 | 56.765 | 102.011 |
| Recorded pipeline waits above 1.5 ms | 5 | 3 | 3 | 4 |
| Resident graphics | 3966 | 3759 | 3937 | 4083 |

The previous policy predicted up to 1536 same-pixel variants. Reserve 1024
of those slots for immediate mesh neighbors of historical draws, without
following predictions recursively. The earlier candidate must still be
privately owned. Keep the commit and card checks. No shader changes.
Related work [#5242](https://git.larpcity.xyz/larpcity/larp/pulls/5242)
uses a different prediction policy. The public comments endpoint returned 404.

Both orders had fewer long frames. Worst frame and excess time were mixed.
The 121 s hitch persists even without a pipeline wait. Startup residency varied
despite equal 83652-entry manifests. The one-off 90.568 ms outlier was in a
different build. No claim of a general queue fix. A copy-fence poll alone
reduced pending waits but produced 12/4/2 long frames against 10/5/2.
Direct translation remains the benchmark default under the 2% promotion rule.
No live settings changed.

## Separate a verified camera cut

Run the Rust scorer on the complete, already time-trimmed recorder frames.csv.
Build with rustc --edition 2024 scripts/route_score.rs -o <scratch>/route_score.exe.
Pass 120.85 121.05 followed by one or more CSV paths for this fixed route only.
The full row preserves the benchmark. The filtered row omits intervals ending
in [120.85,121.05) seconds from DLSS initialization. Never join the portions
before and after the cut for a rolling window. Confirm the cut again after
route or timing changes. Do not discard a slow frame based on duration.

An unscored game-window capture showed the car at 120.964–120.979 s and
poolside at 120.994–121.014 s. No black image was observed in those samples.
Scored runs used normal screenshots only. Excluding the cut, counts over
35 ms changed 9 to 8 and 9 to 4. The slowest five seconds in both candidate
runs ended near 126.05 s at 45.33 and 45.64 FPS. Keep this slowdown in scope.

## RecorderMain benchmark instrumentation and RT submission

Use the current recorder-main-benchmark.env overrides in place of the
previous recorder groups. Retain GPU timestamps for separate diagnostics
only. They force LARP_CARD_TIMES and extra timestamp readbacks. In the
two orders, turning them off changed the slowest contiguous five seconds
from 45.64 to 47.36 and 41.99 to 46.37 FPS. This is measurement overhead.
Do not count it as a production rendering gain. Keep groups identical
on both sides. Preserve full diagnostics for attribution.

Use the upstream [RT batch option](https://git.larpcity.xyz/larpcity/larp/commit/c15b2c3f)
in this isolated benchmark only. Do not change user or release defaults.
The 140 s screen used the same executable, 83652-entry manifests, GPU
timestamps off, identical route and 120.85–121.05 s cut policy.

| Gameplay metric | Control A | Batch A | Batch B | Control B |
| --- | ---: | ---: | ---: | ---: |
| Over 35 / 40 / 50 ms | 11/6/1 | 10/3/1 | 7/0/0 | 11/9/3 |
| Unfiltered counts | 12/7/2 | 12/5/2 | 9/2/1 | 12/10/4 |
| FPS | 58.13 | 58.24 | 58.12 | 58.08 |
| 1% / 0.1% lows | 33.82/22.25 | 34.96/24.52 | 34.77/26.51 | 33.18/20.31 |
| P95 / P99 ms | 20.46/24.50 | 20.41/24.13 | 20.48/24.64 | 20.52/24.38 |
| Worst ms | 64.660 | 58.817 | 39.859 | 75.493 |
| Slowest five seconds FPS | 46.37 | 47.45 | 46.24 | 45.84 |
| Initial hitch ms | 469.2 | 509.9 | 499.7 | 502.3 |
| Graphics pipelines retained | 3937 | 3937 | 3764 | 3828 |

No gameplay errors. Batch A and Control B logged a dropped indirect
execution at the cut. The warning reports once per signature. Inspect
future captures for recurrence. Low sample counts and different startup
retention limit generalization. No cross-device validation.

## RecorderMain baseline with sparse pipeline residency

Run `pwsh -File scripts/Apply-RecorderMainBenchmark.ps1 -Source <checkout>`
on a clean disposable 01d42d5 checkout. After the neighbor control the
[local patch](../patches/prod/c532fd1e8edb3d088c13874a8bd2cbda3d304e77/compat-sparse/integration.patch)
produces tree c35da5565754c2066ccde81bd9dab006fb433ebc. The recorder-only
recipe is unchanged. Related [upstream work](https://git.larpcity.xyz/larpcity/larp/pulls/5242)
prioritizes background work on AMD. This experiment selects startup
residency candidates from real prior draws, up to 1536 additional hints.
Empty history yields none. Predictions never enter the draw history.
Card and commit limits still apply. Shader translation and blob keys stay
unchanged. Prime each executable's warm manifest independently.

Use configuration/recorder-main-benchmark.env with isolated fixture paths,
the same original 1588-key seed, 4K DLSS Performance M, 60 FPS cap, FG off.
Record through second 301. Score 3–300 seconds and report the cut separately.
Do not use the diagnostic learned-history or preview seeds for validation.

| Metric | Control A | Native A | Native B | Control B |
| --- | ---: | ---: | ---: | ---: |
| Manifest loaded | Yes | No | Yes | Yes |
| Gameplay over 35 / 40 / 50 ms | 21/9/2 | 11/3/1 | 11/8/2 | 18/8/4 |
| With cut | 23/11/3 | 12/4/2 | 13/10/3 | 20/10/5 |
| FPS | 56.57 | 56.46 | 56.24 | 56.17 |
| 1% / 0.1% lows | 34.82/21.17 | 37.23/27.01 | 36.38/24.90 | 34.98/21.80 |
| P95 / P99 ms | 21.41/23.70 | 21.57/23.55 | 21.72/24.09 | 21.80/24.13 |
| Worst gameplay ms | 155.599 | 50.034 | 62.461 | 114.887 |
| Slowest five seconds FPS | 46.72 | 46.16 | 46.21 | 45.82 |
| Frames in 54–60 FPS band | 43.06% | 42.81% | 42.49% | 42.52% |
| Entry ms | 492.9 | 517.5 | 525.9 | 517.9 |
| Resident graphics pipelines | 3764 | 5145 | 5145 | 3808 |
| PSO waits, including cut | 48 | 33 | 23 | 49 |
| Summed PSO wait ms, including cut | 645.64 | 318.53 | 259.03 | 575.57 |
| Worst at 275–280 s, ms | 155.599 | 23.872 | 24.644 | 114.887 |

Native A generated its manifest with zero shader misses. Use the warm B
pair for the matched estimate (18 to 11, 38.9% fewer over 35 ms). The four
runs together gave 39 to 22 (43.6% fewer). Wait sums can overlap. Eight of
nine waits from the original hitch disappeared in both native runs. Higher
residency costs memory and startup work. No improvement in sustained FPS
or latency across all scenes is established. Both controls warned of a
dropped indirect execution once per signature. The lows and band still miss
the targets. Whole-route observations on one NVIDIA system only.

### Multiple confirmed transitions

Use `route_score 120.85 121.05 --cut 277.45 277.85 frames.csv` only on the
matching five-minute route. The second window covers the recorded cinematic
director handoff to gameplay, observed at 277.46–277.54 s across four passes.
The first window covers a verified visual cut. Recheck timing before reuse.
The scorer reports every supplied half-open interval separately and retains
the full result. It resets rolling windows on exclusions. Additional ordered
windows may be supplied with repeated `--cut START END` arguments. Reset
requests by themselves do not establish visible cuts. Keep the complete
transition timeline in the inspector even for markers outside excluded windows.

With both exclusions the two controls had 20 and 17 frames over 35 ms. The
native passes each had 11 (40.5% fewer combined). The matched warm pair had
17 and 11. This is a secondary analysis of the same four runs.

### Sparse pipeline cache identity

After c35da5565754c2066ccde81bd9dab006fb433ebc, replay the
[manifest registration](../patches/prod/c532fd1e8edb3d088c13874a8bd2cbda3d304e77/compat-manifest/integration.patch)
to get b102b512eca218d9b58207eed774d081a0c9c812. The previous run tables
describe the original build. Changes to created/sparse.rs now participate
in the pipeline fingerprint. Warm each distinct manifest before scoring.
No shader translation changes. The neighbor control omits both patches.
The optional view and lead overlays together now produce
c55e8f87c02ff6f211b604c27212dc18904c8220. Verify with
`cargo test --locked -p larp-gpu --test pipeline_sources`.

### Mesh residency comparison

The benchmark now adds [mesh prediction](../patches/prod/349b7cf531709508c2b0b1167a00372a65965a17/compat-mesh-state/integration.patch)
after registration. Use -SparseControl to omit mesh and later layers. The historical
-MeshControl tree is 6a169665e13f49cd01ca84d6bb7a1df0ec81b673 or
79d56fdf6c4f1dcc2d766338de3b2934bd54985a with view and lead diagnostics.
The predictor uses exact state and local draw history at startup only.
Up to 1,024 extra hints remain subject to existing memory guards.
It added 635 resident graphics pipelines here. No draw or quality changes.

Both warm diagnostic binaries predate manifest registration and shared
the same seed. Results after the two confirmed transition windows, 3–300 s.

| Metric | Sparse A | Mesh A | Mesh B | Sparse B |
|---|---:|---:|---:|---:|
| Over 35 / 40 / 50 ms | 5/3/1 | 3/1/0 | 9/6/3 | 16/11/5 |
| Over 35 ms including transitions | 7 | 5 | 11 | 17 |
| FPS | 56.52 | 56.04 | 56.17 | 56.45 |
| 1% / 0.1% lows | 37.83/28.59 | 37.34/28.99 | 35.25/18.02 | 34.23/18.19 |
| P95 / P99 ms | 21.61/23.57 | 21.97/23.91 | 21.73/23.48 | 21.54/23.69 |
| Maximum ms | 51.675 | 48.039 | 259.477 | 234.782 |

Over 35 ms fell 21 to 12 combined. The waits around 204, 235 and 247 s
were absent on both mesh passes. Both B runs had a SmallSend slice over
200 ms. No consistent improvement in FPS, worst frame or lows. Each log
had the same indirect execution warning. Rewarm the registered trees
separately before release validation.

### Spare residency hints, reversed comparison

Keep the [independent-draw predictor](../patches/experiments/recorder-main/compat-known-variants/integration.patch)
experimental. Compare against the registered mesh baseline with identical
view, lead and upload probes, the same route and an independently warmed
manifest per build. A ran control first and B ran candidate first.
The candidate kept 6,008 graphics pipelines resident versus 5,778 on
the reversed control. More resident pipelines did not reliably reduce stalls.

| Metric | Mesh A | Extra A | Extra B | Mesh B |
|---|---:|---:|---:|---:|
| Entry maximum (ms) | 491.4 | 496.6 | 495.4 | 536.4 |
| Over 35 / 40 / 50 ms including cuts | 10/6/3 | 8/6/2 | 8/3/2 | 3/2/1 |
| Over 35 / 40 / 50 ms outside cuts | 8/4/2 | 6/4/1 | 6/2/1 | 2/1/0 |
| Average FPS | 56.57 | 56.36 | 56.44 | 56.30 |
| 1% / 0.1% lows | 37.32/26.18 | 37.32/27.30 | 38.24/28.68 | 37.51/29.49 |
| P95 / P99 ms | 21.41/23.44 | 21.58/23.87 | 21.53/23.42 | 21.87/23.73 |
| Maximum ms | 60.495 | 52.961 | 54.985 | 42.404 |
| In 54–60 FPS band | 42.44% | 42.10% | 42.62% | 42.34% |
| Slowest five seconds, FPS | 46.58 | 45.53 | 46.10 | 45.63 |

Use 3–300 seconds and both confirmed exclusions above except for entry
and the explicitly inclusive row. Combined counts outside cuts were 10
versus 12 over 35 ms and 3 versus 2 over 50 ms. Keep the individual
runs because rare events reversed direction. Each had 53 title history
resets. The reset around 15.9 seconds fell inside a long frame in all
four runs. A reset alone does not justify removing that frame.

### Diagnostic follow-up on the mesh control

These measurements have different instrumentation and do not enter A/B scoring.
Across the four matched runs the measured Reflex sleep per frame grew from
10.36–10.72 ms at 195–200 seconds to 13.45–14.03 ms at 202–207 seconds.
In a separate GPU timing pass, graphics queue time grew from 18.43 to
21.39 ms per frame in the reporting windows ending near 200 and 210 seconds.
Grass, trees, opaque geometry and lighting accounted for 2.05 ms of the
increase. DLSS stayed near 1.49 ms. Retain quality and Reflex settings.

A 688.287 ms frame at 4.993 seconds in the GPU timing pass contained
651.493 ms in Queue overlapping 657.714 ms in Land. These are CPU scopes.
Their timing does not identify a shared lock. No Land scope exceeded 10 ms
on the four matched runs. Avoid using the diagnostic outlier for baseline scoring.

With GPU profiling off, a separate 24-second CPU capture recorded three frames
over 35 ms after second three. The 38.534 ms frame at 15.920 seconds included
27.409 ms in title waits. The two longest waits ended 9 microseconds after
semaphore signals from the same thread. Its two inner event waits lasted
12.943 and 10.946 ms and ended after signals from distinct title workers.
Concurrent pipeline creation took 15.285 ms without a matching pipeline wait.
Preserve matching executable symbols before the next worker capture.

### Combined pipeline priming screen

Keep [guarded priming](../patches/experiments/recorder-main/compat-guarded-prime/integration.patch)
outside the baseline. On the registered mesh stack with view, lead, upload
and capture-trigger probes, the patch changes c73b7208b288402cacc7caec0ea3ccdd976b159a
to 79a3c106180b28e84835bbb194115a15851cd439. For a clean production replay
without those probes, use 6a169665e13f49cd01ca84d6bb7a1df0ec81b673 to
152717bd42c94727ad29d497d1f16b010db331a2. Warm each manifest independently.
Keep the mesh profile and append bindphases and psouse to its recorder selector.
Score 3–140 s, with the confirmed [120.85,121.05) cut separately reported.

| Metric | Mesh A | Guarded A | Guarded B | Mesh B |
|---|---:|---:|---:|---:|
| Entry maximum ms | 498.1 | 543.3 | 536.7 | 493.6 |
| Over 35 / 40 / 50 ms including cut | 11/3/1 | 8/5/1 | 10/6/4 | 8/5/2 |
| Over 35 / 40 / 50 ms outside cut | 9/1/0 | 6/3/0 | 8/4/2 | 6/4/1 |
| FPS | 57.53 | 57.88 | 57.79 | 57.91 |
| 1% / 0.1% lows | 33.78/25.57 | 34.22/24.77 | 32.33/21.57 | 34.30/23.98 |
| P95 / P99 ms | 21.29/25.30 | 20.79/24.87 | 20.89/25.64 | 20.66/24.34 |
| Worst ms | 49.988 | 48.233 | 78.302 | 52.092 |
| 54–60 FPS share | 45.04% | 46.69% | 45.30% | 46.96% |
| 227-list frame near 15.9 s, ms | 49.988 | 47.853 | 56.005 | 52.092 |
| Slow driver binds in that frame | 74 | 46 | 46 | 70 |
| Of those, first calls | 67 | 45 | 45 | 63 |

Excluding the cut, 15 to 14 over 35 ms fails both the repeated direction and
10% gates. Over 40 ms rose from 5 to 7. The extra root and PSO recording
reduced first-use counts without reducing the hitch consistently. A separate
discarded prototype consumed the NVIDIA first-bind guard before gameplay.
It recorded 24 slow second calls overlapping a first. Both controls and
both guarded passes recorded zero. Retain upstream #801 on actual gameplay binds.

At 102.761 seconds in Guarded B one worker made 139 slow graphics binds
to 139 distinct previously used pipelines, taking 34.265 ms total within a
78.302 ms interval. The other three passes did not reproduce this burst at
the same point. No pipeline wait was recorded in that interval. No observed
driver-cache trim or matching shader compile establishes a cause. CPU scope
timings include time off CPU. Never sum concurrent worker times as frame time.

## Background shader work and repeated pipeline binds

Keep the mesh default. This diagnostic pair uses the preceding Mesh B control
and the same trigger-enabled executable and recorder selectors. Only the
private candidate sets LARP_D3D12_BACKGROUND=0. The device accepted the
request. This changes the manifest identity. Discard the first candidate
pass (new manifest) and score its warm rerun with 83,657 entries loaded.
Both logs contain the same indirect execution warning. No errors were logged.

| Metric, 3–140 s | Mesh B | Background work disabled |
|---|---:|---:|
| Entry maximum ms | 493.6 | 498.9 |
| Over 35 / 40 / 50 ms including cut | 8/5/2 | 13/6/0 |
| Over 35 / 40 / 50 ms outside cut | 6/4/1 | 11/4/0 |
| FPS outside cut | 57.91 | 57.80 |
| 1% / 0.1% lows outside cut | 34.30/23.98 | 34.01/24.74 |
| P95 / P99 ms outside cut | 20.66/24.34 | 21.00/25.46 |
| Worst ms outside cut | 52.092 | 47.123 |
| 54–60 FPS share outside cut | 46.96% | 47.89% |

Across the whole raw capture, filter psouse to prior counts 101–65535
with no concurrent first call. Group by frame, worker and prior count.
The largest group fell from 44 to 2. Total recorded slow calls in this
subset fell from 401.223 to 149.563 ms summed across workers. Neither
measure establishes time saved on the critical path. The 35 ms count
worsened, so this candidate failed screening. No reverse pair warranted.

At 97.161 and 97.204 s the same worker and pipeline had shader stage setup
peaks of 2.349 and 8.517 ms. Descriptor tables and samplers reached
4.835 ms on another worker. At 122.526 s an 8.782 ms setup overlapped a
10.363 ms submission call. Investigate scheduling versus actual setup
work before changing that path. The peaks cannot be added together.

## Grouped heap retention in the working benchmark profile

Retain LARP_H3_HELD_SET=1 in the private benchmark profile under the
2% improvement rule. This is an existing upstream runtime switch in
[draw.rs](https://git.larpcity.xyz/larpcity/larp/src/commit/01d42d501e2310af5358f2f4069841a8da525b05/crates/larp-gpu/src/draw.rs).
The list keeps an unchanged collection of owned buffer copies together
instead of holding each one separately. The control uses 0 explicitly
to enable the same heap-pass reports. For older results omit this key
unless specified. No executable or live configuration change.

Same mesh executable with trigger probes, bindphases and psouse, isolated
seed, 83,654 warm manifest entries in each run. Score 3–140 seconds at
4K DLSS Performance, 60 FPS cap, FG off. Gameplay excludes the confirmed
[120.85,121.05) cut. Columns are in execution order.

| Metric | Off A | On A | On B | Off B |
|---|---:|---:|---:|---:|
| Entry maximum ms | 510.6 | 570.0 | 526.1 | 542.5 |
| Over 35 / 40 / 50 ms including cut | 11/5/4 | 7/2/2 | 6/2/1 | 7/3/1 |
| Gameplay over 35 / 40 / 50 ms | 9/4/3 | 5/1/1 | 5/1/0 | 5/1/0 |
| FPS | 57.96 | 58.06 | 58.10 | 57.56 |
| 1% / 0.1% lows | 34.16/22.81 | 34.79/26.26 | 35.92/26.94 | 33.97/26.71 |
| P95 / P99 ms | 20.65/24.93 | 20.71/24.85 | 20.43/23.81 | 21.19/25.81 |
| Worst gameplay ms | 55.114 | 57.348 | 48.180 | 45.473 |
| 54–60 FPS share | 46.86% | 46.61% | 46.94% | 44.21% |
| Mean heap pass ms | 0.993 | 0.584 | 0.593 | 1.021 |
| Windows reporting 1.00 passes/frame | 25 | 25 | 28 | 26 |

Heap time is the unweighted mean of the indicated log windows. It fell
41% and 42%. Gameplay over 35 ms fell from 14 to 10 combined, but the
reverse pair tied. The two pairs do not confirm a repeatable reduction
in hitch count. Both worst gameplay frames increased by 2–3 ms near
15.9 seconds. Investigate that separate 227-list burst. No errors or
obvious corruption in the sampled images. On A logged the previously
observed indirect execution warning. Keep checking it on subsequent runs.

## Same-setting repeatability at the 227-list burst

Do not score the explicit scoped barrier runs as a switch comparison.
The GPU module reads an opt-in, but the host's fast_defaults.rs sets
LARP_SCOPED_RT_BARRIERS=1 when omitted. Both implicit runs show that
assignment in the fast_defaults log. Both explicit runs report 1 in
the supplied environment. Check both log sources before launching a
candidate. No new profile entry or barrier performance claim.

The first column reuses On B above. All four have grouped retention and
the same warm manifest (83,654 entries), route and scoring window.

| Metric | Implicit 1 | Explicit 1 | Explicit 2 | Implicit 2 |
|---|---:|---:|---:|---:|
| Entry maximum ms | 526.1 | 528.6 | 521.3 | 487.5 |
| Over 35 / 40 / 50 ms including cut | 6/2/1 | 7/4/1 | 9/3/1 | 10/9/3 |
| Gameplay over 35 / 40 / 50 ms | 5/1/0 | 5/2/0 | 8/2/0 | 8/7/2 |
| FPS | 58.10 | 58.06 | 58.04 | 57.79 |
| 1% / 0.1% lows | 35.92/26.94 | 35.56/25.76 | 34.95/25.74 | 32.89/21.13 |
| P95 / P99 ms | 20.43/23.81 | 20.52/24.06 | 20.68/24.29 | 20.74/25.29 |
| Worst gameplay ms | 48.180 | 45.343 | 45.419 | 82.497 |
| 54–60 FPS share | 46.94% | 46.53% | 46.09% | 46.45% |
| 227-list frame ms | 48.180 | 39.995 | 45.419 | 82.497 |
| RT build calls | 309 | 309 | 305 | 324 |
| Slow first pipeline binds | 81 | 78 | 58 | 63 |
| Longest title call-end to execute-start gap ms | 17.811 | 8.470 | 8.955 | 43.648 |
| Title cycle delta during gap | 16172 | 17970 | 20066 | 18270 |

The 42.502 ms difference between fastest and slowest burst includes
35.178 ms difference in the longest gap between the title thread's
call and execute markers. Only 18,270 thread cycles accrued during
43.648 ms. This identifies a mostly inactive thread, not which object
or scheduler event delayed it. Keep the frame. Check the handoff chain
rather than attributing this difference to RT barrier work. No logged
errors. The latter two runs had the previously observed indirect warning.

### What released the title thread in the 227-list frame

The grouped benchmark with the 83,654-entry warm manifest was sampled
from DLSS +13 to +19 s. Add cpu, scheduler, quiet, wakes, locks, recording,
listlinks, mutexes, runnable and pipelinebind to bindphases, psouse and the
profile groups. This is a diagnostic capture, not a scoring run. The CPU
sampler reported 1,115 rounds and 1,062.5 ms of its own time. All
299 measured intervals were retained, three above 35 ms, two above 40
and one above 50. No lost recorder events. The indirect warning appeared
later, outside this capture. No errors or obvious screenshot corruption.

At +15.977 s the 83.204 ms frame included 68.697 ms of title waits.
The longest successful wait on semaphore 5204 ran 45.465 ms. Its only
matching recorded signal was from thread 11308, 8 microseconds before
return. That thread waited 45.851 ms on event 6944 (44.923 ms overlap).
Worker 3668 set that event 9 microseconds before the inner wait returned.
The intermediary signaled the semaphore 534 microseconds after waking.
Handles and thread identifiers describe this capture only.

Worker 3668 completed 38 slow binds totaling 14.480 ms during the
overlap. Nested inside those were 23 slow pipeline calls totaling
9.116 ms, 20 with no prior calls. Of ten CPU samples during the overlap,
five had a caller at draw.rs:12449 (ExecuteIndirect), four in the
pipeline bind timer and one at draw.rs:8093. The module was the NVIDIA
driver for eight samples and ntdll for two. Caller addresses were
resolved against the matching executable and private PDB. Sample counts
are not durations. The dispatchprobe timer covers direct dispatch only.
Measure indirect issue latency before changing barriers or pipeline policy.

A prior diagnostic with different probes had the same two-stage handoff
but two different final workers. The earlier worker recorded 18 RT batches.
The later worker recorded 26 first-pipeline markers. The 83 ms frame's
last signaling worker had no recorded RT batches. Do not infer that RT
build count alone explains the delay or sum nested and parallel work.

### Admission versus first-call cost

A six-second diagnostic capture beginning 13 seconds after DLSS added
indirect, bindphases, psouse, pipelinebind, CPU and wake tracing. The
first run generated a manifest. The second loaded 83,654 entries.
Neither is a scored performance run. Both had zero dropped recorder events.

| Metric | Initial | Warm |
|---|---:|---:|
| 227-list interval ms | 56.244 | 43.382 |
| Title wait on semaphore ms | 14.090 | 9.625 |
| Worker signaling the intermediary | 35660 | 28244 |
| Indirect recording ms | 0.4505 | 0.3056 |
| Completed slow binds ms | 7.763 | 4.977 |
| Nested slow pipeline calls ms | 3.009 | 1.589 |
| Matched admission peaks on this worker | 12 | 10 |
| Admission peak sum ms | 4.522 | 3.213 |
| Matching first worker | 4960 | 43828 |

Use worker events ending between the start of the title wait and the
worker signal, 2892322–2905893 and 2892786–2901889 µs respectively.
These are completion-based sums, not time clipped to interval edges.
The initial 14.480 ms figure used a wider window and is superseded here.
Indirect events include ordinary and split calls. Capturing every issue
generated over one million events in six seconds. Omit indirect for scoring.

Reprocessing the preceding four same-setting runs in table order gave
27, 15, 6 and 1 cross-worker first-call matches in the 227-list frame.
The 82.497 ms frame had only one admission peak of 229 µs. The guard
cannot explain a 43.648 ms gap on that evidence. Keep the NVIDIA safety
guard. In the two detailed captures the workers exchanged first-call roles
on other pipelines. Do not count the same driver call and its overlapping
admission against the critical path twice.

## Retain lazy title barriers in the private benchmark

Use LARP_LAZY_BARRIERS=1 with grouped heap holds. This existing
[upstream option](https://git.larpcity.xyz/larpcity/larp/pulls/1181)
batches eligible title barriers until the next work or reset boundary.
The configuration is runtime-only. It does not change rendering quality,
the frame cap or shader identity. Omit it to reproduce the prior controls.
The scoped RT barrier default was enabled in all four runs.

Control A reuses the previous grouped implicit 2 run. The candidate and
reverse control used the identical lightweight trigger build and seed,
with bindphases and psouse added to the profile recorder groups. Both
control configuration inventories matched byte for byte. So did both
candidate inventories. Only user.env changed between arms. The startup
log reported the lazy switch only in the candidate runs, and all four
loaded the 83,654-entry manifest. The full indirect timer was off.

| Metric | Control A | Lazy A | Lazy B | Control B |
|---|---:|---:|---:|---:|
| Entry maximum ms | 487.5 | 508.5 | 522.5 | 502.0 |
| Over 35 / 40 / 50 ms including cut | 10/9/3 | 7/3/1 | 7/3/2 | 11/7/0 |
| Gameplay over 35 / 40 / 50 ms | 8/7/2 | 5/2/0 | 5/2/1 | 9/5/0 |
| FPS | 57.79 | 57.90 | 57.77 | 57.60 |
| 1% / 0.1% lows | 32.89/21.13 | 35.64/27.10 | 35.01/25.40 | 33.09/23.55 |
| P95 / P99 ms | 20.74/25.29 | 20.81/24.64 | 20.98/25.04 | 21.16/25.76 |
| Worst gameplay ms | 82.497 | 43.359 | 55.077 | 48.679 |
| 54–60 FPS share | 46.45% | 47.56% | 45.70% | 44.80% |
| 227-list frame ms | 82.497 | 43.359 | 55.077 | 42.655 |

At 3–140 seconds excluding [120.85,121.05), over 35 ms fell 17 to 10
(41.2%) and over 40 ms fell 12 to 4 (66.7%). Including the cut, over
35 ms fell 21 to 14 (33.3%). Both orders improved gameplay counts and
lows. The 227-list frame regressed in the reversed pair. Entry was
about 21 ms slower in each pair. Two older grouped controls also had
five gameplay frames over 35 ms each, so the size of the gain remains
uncertain. Both immediate controls logged the familiar indirect warning.
Neither candidate showed gameplay warnings. No errors or obvious image
corruption in the sampled screenshots. Keep the safety guard and assess
longer routes independently.

## Five-minute grouped lazy run and RT sizing trial

The 300-second grouped lazy run used the same probes as the short pairs.
At 3–300 seconds there were 16,590 intervals and 7/4/2 over 35/40/50 ms.
Excluding [120.85,121.05) and [277.45,277.85) left 16,560 intervals,
5/3/1 spikes, 55.87 FPS, 37.28/28.19 lows, P95/P99 21.95/23.97 ms and
42.81% in band. Entry was 494.2 ms. The last >35 ms frame ended at
125.468 s. Four of seven spikes had title history resets, but 53 resets
occurred. A reset alone is insufficient evidence for exclusion.

In frame 2071 the 51.100 ms interval had 227 lists, 326 RT jobs and
5.725 ms of recorded RT preparation, including 0.502 ms sizing. The
next interval had 227 lists, 51 jobs and 0.656 ms preparation. DXGI
took 0.397 ms in the slow frame.

### RT size reuse stays experimental

Only add LARP_RT_SIZES_CACHE=1 to the private grouped lazy configuration
above. Reuse Lazy B as the first control, then run two cache passes and
a fresh control. Startup confirmed the switch and 83,654 manifest
entries. Both control inventories matched and both candidate inventories
matched. Each used the same executable and instrumentation. Sum rtsize
field A in [3,140) seconds before cut removal. It measures worker time,
including concurrent work. Score frames outside [120.85,121.05).

| Metric | Control A | Cache A | Cache B | Control B |
|---|---:|---:|---:|---:|
| Entry ms | 522.5 | 518.8 | 518.3 | 503.8 |
| Sizing ms | 410.99 | 157.64 | 154.15 | 401.64 |
| Over 35 / 40 / 50 ms including cut | 7/3/2 | 8/3/3 | 12/6/1 | 8/6/2 |
| Gameplay over 35 / 40 / 50 ms | 5/2/1 | 6/2/2 | 10/4/1 | 6/4/1 |
| FPS | 57.77 | 57.94 | 57.76 | 57.82 |
| 1% / 0.1% lows | 35.01/25.40 | 34.39/24.63 | 33.44/23.49 | 34.90/24.72 |
| P95 / P99 ms | 20.98/25.04 | 20.75/25.18 | 21.11/25.57 | 20.78/24.49 |
| Worst gameplay ms | 55.077 | 57.221 | 65.617 | 53.384 |
| 54–60 FPS share | 45.70% | 46.73% | 45.17% | 45.88% |

Sizing work fell 61.6%, but both orders had more >35 ms frames and
lower lows. Keep sizing off. Both cache passes logged an indirect
execution drop warning. No errors or obvious corruption in sampled images.
The data do not establish that the cache caused the warning or spikes.

Cache B frame 1950 took 65.617 ms. Its slow SetPipelineState calls
totaled 60.335 ms across workers versus 19.917 ms at the corresponding
control B frame. Two workers overlapped on a pipeline with 4,268
prior calls for 4.697 and 4.987 ms, then another with 354 prior calls
for 3.739 and 3.622 ms. These spans overlap and cannot be added as
elapsed time. Inspect cross-worker stalls on previously used pipelines
before changing first-use logic.

## Repeated bind overlap and final frame waits

In Lazy A, Lazy B, the first 140 seconds of the grouped lazy long run
and size control B, match psouse end times to presentation intervals
at 3–140 s including the cut. Of 302 calls with a prior use lasting
at least 1 ms, one ended in an interval over 35 ms. For each of the
302 calls, require at least 500 µs overlap with a recorded psouse on
a different thread. Thirteen had a same-address partner, 132 had a
different-address partner. These categories can overlap. None of the
13 ended in a >35 ms interval. Narrowing first-bind safety or adding
a repeated-use lock is unsupported by these observations.

### 350 µs spin margin stays off

Use the same profile and warm seed as size control B (control A here).
Only the two middle runs specify LARP_FRAME_SPIN_US=350. Both logged
350 µs and both configuration inventory pairs matched. All four loaded
83,654 entries. Score 3–140 seconds outside [120.85,121.05).

| Metric | Control A | Spin A | Spin B | Control B |
|---|---:|---:|---:|---:|
| Entry ms | 503.8 | 514.6 | 460.5 | 491.3 |
| Over 35 / 40 / 50 ms including cut | 8/6/2 | 11/7/6 | 10/3/0 | 7/4/1 |
| Gameplay over 35 / 40 / 50 ms | 6/4/1 | 9/5/4 | 8/2/0 | 5/2/0 |
| FPS | 57.82 | 57.81 | 57.98 | 57.78 |
| 1% / 0.1% lows | 34.90/24.72 | 32.18/18.65 | 34.70/25.76 | 35.49/26.88 |
| P95 / P99 ms | 20.78/24.49 | 20.97/25.32 | 20.50/24.39 | 20.84/24.21 |
| Worst gameplay ms | 53.384 | 96.824 | 48.509 | 43.438 |
| 54–60 FPS share | 45.88% | 45.15% | 47.88% | 45.60% |

Both orders had three extra gameplay frames over 35 ms with spin.
Spin A and control B logged whole driver cache reads of 6.676 and
6.069 seconds respectively before the first pipeline. Spin A also
logged an indirect execution drop warning. No errors or obvious
corruption in the sampled images. Spin A frame 10034 at 110.708 s
had 78 first-use markers and 82 slow pipeline calls totaling 192.115 ms
across workers in 96.824 ms. The total includes overlaps. The spike
was absent in Spin B. Keep the standard timer and treat this burst as
a separate first-use investigation.

## Shared table lookup on RecorderMain

[Upstream and bridge](../patches/prod/fd4026983353d6e5ed6e82aa19a78f7d6ee2ad31/README.md)
use the indirect overlay build, with indirect timing disabled. Compare
LARP_SINGLE_WORD_TABLE=0 and 1 in private user.env on the same executable.
The seed contained 83,657 manifest entries and both pairs matched their
respective inventories. This measures the enabled path against its fallback.
Exclude [120.85,121.05) at 3–140 s. Entry is separate.

| Metric | Control A | Enabled A | Enabled B | Control B |
|---|---:|---:|---:|---:|
| Entry ms | 566.2 | 572.4 | 541.2 | 508.4 |
| Over 35 / 40 / 50 ms including cut | 8/4/3 | 6/2/1 | 8/4/2 | 7/4/2 |
| Gameplay over 35 / 40 / 50 ms | 7/3/2 | 4/1/0 | 6/2/1 | 6/3/1 |
| FPS | 58.01 | 57.89 | 57.93 | 58.03 |
| 1% / 0.1% lows | 34.30/22.62 | 36.10/27.22 | 35.15/25.12 | 34.90/25.14 |
| P95 / P99 ms | 20.59/23.86 | 20.78/24.29 | 20.70/24.50 | 20.51/24.10 |
| Worst gameplay ms | 70.561 | 46.844 | 60.869 | 50.139 |
| 54–60 FPS share | 46.25% | 43.77% | 46.33% | 47.25% |

Gameplay counts over 35 ms fell 13 to 10 and over 40 ms fell 6 to 3.
The second pair tied on >35 ms, with a longer maximum and lower band
share. P95 and P99 rose in both pairs. Only control A logged a full
driver cache read. Both enabled runs and control A logged an indirect
execution drop warning. No errors or obvious corruption in sampled
screenshots. Promoted to the working benchmark after approval. The second order tied
over 35 ms. Both reduced counts over 40 ms, and neither increased counts
over 50 ms. The combined reductions were 23.1%, 50% and 66.7% at 35, 40
and 50 ms respectively. Including the cut, counts over 35 ms fell from
15 to 14. The first control alone had a full driver cache read, so the
magnitude of the benefit is uncertain.

Use `pwsh -File scripts/Apply-RecorderMainBenchmark.ps1 -Source <checkout>`
on a disposable clean 01d42d5 checkout. After mesh, replay view, lead,
upload, trigger, indirect and the single-table bridge. The final tree is
`0dce4ff72edc3df04f3196b36946edde78bee130`. Use `-MeshControl` for the
historical mesh tree. To reproduce this matched control use the new
tree and replace the single-table setting with 0 in the isolated
user.env. Merge configuration/recorder-main-benchmark.env once and
append bindphases,psouse to its feature list for this comparison.
Keep the recorder-only and historical production series unchanged.

A separate review of the preceding seven recordings at 110–111 s found
90–94 first-bind markers per run. Each observed an available make
result, none recorded a pipeline wait there, and only one interval
exceeded 35 ms. This rules out a recorded wait on creation for that
burst. It does not establish that each result was resident at startup.


## Five-minute shared table baseline

Use 3–300 seconds, excluding only [120.85,121.05) and [277.45,277.85)
for gameplay. The earlier grouped lazy run is historical context.

| Metric | Grouped lazy | Shared table |
|---|---:|---:|
| Entry ms | 494.2 | 513.4 |
| Over 35 / 40 / 50 ms including cuts | 7/4/2 | 8/6/1 |
| Gameplay over 35 / 40 / 50 ms | 5/3/1 | 6/4/0 |
| FPS | 55.87 | 56.15 |
| 1% / 0.1% lows | 37.28/28.19 | 37.24/28.04 |
| P95 / P99 ms | 21.95/23.97 | 21.77/23.93 |
| Worst gameplay ms | 51.10 | 48.58 |
| 54–60 FPS share | 42.81% | 43.15% |

The shared table run had 5,038 intervals faster and 4,423 slower than
the band among 16,643 gameplay intervals. The 225–240 s stretch averaged
48.93 FPS with 98.3% GPU busy. The lows and frame band still miss target.

## Packed grass screening on the shared table baseline

[Separate pilot](../patches/experiments/recorder-main/larpcity-b2724db/b2724dbbd5896ead4746d365426d1d34ce350193/README.md).
One executable, LARP_PACKED_GRASS=1 then 0. Prime each manifest
independently. Keep the same profile, input, draw history and 3–140 s
window as shared table. Exclude [120.85,121.05) only for gameplay.

| Metric | Warm off | Warm on |
|---|---:|---:|
| Manifest entries | 83,671 | 83,652 |
| Entry ms | 506.4 | 507.4 |
| Over 35 / 40 / 50 ms including cut | 9/5/1 | 9/4/1 |
| Gameplay over 35 / 40 / 50 ms | 7/3/0 | 8/3/0 |
| FPS | 57.83 | 57.56 |
| 1% / 0.1% lows | 34.28/25.38 | 34.10/24.39 |
| P95 / P99 ms | 20.93/24.84 | 21.24/24.98 |
| Worst gameplay ms | 46.528 | 47.678 |
| 54–60 FPS share | 46.77% | 44.67% |

Both warm runs made 83,652 pipelines with zero shader misses and no
logged errors. Queue wait warnings occurred in both runs and an indirect
drop warning in the control. No obvious corruption in sampled screenshots.
Both pairs were created on the enabled run. The runtime addresses do
not establish that either was drawn. Separate manifests and ordinary
variance limit attribution. No promotion or reversal trial because the
first screen showed no improvement. Restored the shared table source.

Near 15.95 s both frames recorded 227 lists. The off frame had 68
slow SetPipelineState calls with zero prior uses totaling 22.219 ms
across workers, the enabled frame 65 totaling 26.375 ms. The busiest
individual worker accumulated 11.297 and 10.814 ms respectively across
all recorded slow pipeline calls. Overlap precludes summing worker
times as frame cost. DXGI took 0.420 and 0.350 ms. The long gaps
outside title calls remain unattributed with this feature selection.


## Title handoff on the shared table baseline

Capture seconds 13–19 from DLSS with the scoring groups plus scheduler,
wakes, locks, recording, listlinks, mutexes, runnable, pipelinebind, gpu,
memory, storage and descriptors. CPU sampling off. Warm manifest 83,657.
312 intervals, zero lost events. Entry 589.3 ms separately. In the
diagnostic window 52.18 FPS, 24.87/17.78 lows, 23.68/27.08 ms P95/P99,
31.41% in band, 2/2/1 over 35/40/50 ms. No errors. The indirect drop
warning appeared later. A single white screenshot cannot verify that
instant visually. This is a diagnostic window, not a scoring pass.

At 15.879 s, frame 2174 took 56.232 ms. Match by time, including the
5.957 ms first wait logged against the preceding frame. The title spent
43.292 ms waiting, 0.399 ms in DXGI. Its longest wait ended 9 us after
the intermediary released the semaphore. The intermediary's own wait
ended 11 us after a compute worker set its event. During the intermediary
wait, 13 admission peaks on that worker totaled 4.905 ms. All 13
involved the same other worker making a first call on the corresponding
pipeline, ending 13–30 us before the waiting bind completed. Do not add
these overlapping costs or bypass the first-bind safety guard.

An earlier signaling worker recorded RT builds. Frame 2174 included
325 preparation jobs across 22 groups. The maximum was 16, below the
threshold for the sorted scratch search in #1793. Of 5.646 ms total
preparation across workers, inputs took 3.094 ms and sizing 0.472 ms.
The [#1810 sizing experiment](../patches/experiments/recorder-main/larpcity-1810/519cfafb57e36dc1216d0c094c1106ad045b78e4/README.md)
improved the small synthetic case but has insufficient scope to explain
the 21.232 ms excess over 35 ms. Leave it outside the baseline.


### Native compute priming stays experimental

[Local pilot](../patches/experiments/recorder-main/compat-native-compute-prime/integration.patch)
on 0dce4ff72edc3df04f3196b36946edde78bee130 produces
6649c5df956867de22ec51c98267e1b01fe3ddf0. Prior guarded priming
recorded a DIRECT list for compute. This experiment records an
unsubmitted COMPUTE list for each retained, unrequested compute PSO
during warmup on native Windows NVIDIA compute. No new switch or
gameplay instrumentation. Each private allocator outlives Close.
The [first-bind guard](https://git.larpcity.xyz/larpcity/larp/commit/4e27a270)
stays intact. Review endpoints were unavailable. Warm manifests
independently. No changes to shader translation or pipeline descriptions.

Eleven tests passed including eligibility, guard, routing, pipeline_sources
and native compute submission on hardware with zero debug warnings/errors.
Locked release built. Full regression skipped for this rejected pilot.
The first run primed 2,681 pipelines without errors and generated a
manifest. Compare the next pilot pass with the fresh control below.
Both used the shared table profile and seed, zero shader misses, and
83,652 completed pipelines. Exclude only [120.85,121.05) at 3–140 s.

| Metric | Warm control | Native prime |
|---|---:|---:|
| Manifest entries | 83,657 | 83,669 |
| Entry ms | 500.6 | 500.6 |
| Over 35 / 40 / 50 ms including cut | 6/3/2 | 11/5/2 |
| Gameplay over 35 / 40 / 50 ms | 4/1/1 | 10/4/1 |
| FPS | 57.81 | 57.76 |
| 1% / 0.1% lows | 35.13/27.06 | 33.94/23.85 |
| P95 / P99 ms | 20.86/24.88 | 20.97/25.10 |
| Worst gameplay ms | 50.114 | 51.241 |
| 54–60 FPS share | 46.39% | 46.16% |

The longest frame at 15.7–16.1 s had 227 and 226 lists respectively.
Between submission calls five and six both had 15 recorded admission
peaks. The largest sum on one worker was 2.306 vs 2.469 ms. These
are compute bindings, not evidence of the physical type of each list.
The pilot logged another indirect drop warning. Both had pre-entry
queue warnings and no errors. No persistent corruption was apparent
in sampled images. No reverse pair given the failed screen. Restored
the shared table source and executable in the isolated fixture.

Across both earlier long runs, 117–140 s excluding the confirmed cut
accounted for 196.2 of 353.3 ms and 144.7 of 341.7 ms of total interval
time beyond 25 ms (shared table and grouped lazy respectively). This
excess is the sum of max(interval minus 25 ms, 0) over gameplay frames.


### Small mip read stack stays experimental

[Local pilot](../patches/experiments/recorder-main/compat-small-mip-stack/integration.patch)
on 0dce4ff72edc3df04f3196b36946edde78bee130 replays to
3dd27c2233d2823b0765f00498921c7a170ae636. The benchmark tree
a26e63891afe71a4a18fffec034bebecf59019a2 differs only in a test
temporary lifetime. Eight targeted checks passed and the four pool
checks passed again after the test edit. Retain up to 512 retired
12 KiB reads within the same 32 MiB limit, without changing ownership,
the pressure flush or the nonblocking lookup. No settings changed.

Detailed recording from 116 to 140 seconds, same warm seed (83,657
manifest entries), no dropped events. Exclude the verified cut at
[120.85,121.05) for gameplay only. Both runs had startup warnings,
no errors and no obvious corruption in sampled screenshots.

| Metric | Shared table | Small stack |
| --- | ---: | ---: |
| Entry, ms | 524.6 | 578.6 |
| Full >35/40/50 ms | 5/3/2 | 8/4/1 |
| Gameplay >35/40/50 ms | 3/1/1 | 6/2/0 |
| Gameplay FPS | 50.55 | 49.85 |
| Gameplay 1% / 0.1% low | 28.96 / 21.19 | 27.73 / 23.99 |
| Gameplay P95 / P99 ms | 25.46 / 30.46 | 26.14 / 33.29 |
| Gameplay worst ms | 57.275 | 42.035 |
| Gameplay 54–60 FPS share | 27.95% | 24.30% |
| 12 KiB calls | 8,128 | 8,351 |
| Sum of 12 KiB call durations, ms | 14.265 | 1.449 |

At 122.5 s the control had four 12 KiB calls totaling 12.10 ms on
the signaling worker. The pilot had two 64 KiB calls totaling 8.14 ms
in the same burst. Wall time includes scheduling delays. The isolated
size improvement did not carry over to the primary count. No reverse
pair. Restored the shared table source and both private executable copies.


### Mixed small mip reads stay experimental

[Local pilot](../patches/experiments/recorder-main/compat-page-mip-stacks/integration.patch)
on 0dce4ff72edc3df04f3196b36946edde78bee130 replays to
aaf1ee04a89168575704bffdcb746598176db3a2. It replaces the previous
experiment for this comparison. Reuse retired 4 KiB multiples through
64 KiB with a 16 MiB aggregate ceiling inside the original 32 MiB.
The 64 KiB case can still borrow a larger general buffer. Eight targeted
tests passed. Same warm seed and recorder settings as the previous
116–140 second comparison. No lost events, errors or visible corruption
in sampled screenshots. Startup warnings remain.

| Metric | Shared table | 12 KiB | Mixed |
| --- | ---: | ---: | ---: |
| Entry ms | 524.6 | 578.6 | 577.7 |
| Full >35/40/50 ms | 5/3/2 | 8/4/1 | 6/3/1 |
| Gameplay >35/40/50 ms | 3/1/1 | 6/2/0 | 4/1/0 |
| Gameplay FPS | 50.55 | 49.85 | 48.85 |
| Gameplay 1% / 0.1% low | 28.96 / 21.19 | 27.73 / 23.99 | 28.50 / 24.20 |
| Gameplay P95 / P99 ms | 25.46 / 30.46 | 26.14 / 33.29 | 26.66 / 32.47 |
| Gameplay worst ms | 57.275 | 42.035 | 44.878 |
| Gameplay 54–60 FPS share | 27.95% | 24.30% | 21.88% |
| Small reads, whole window | 22653 | 22765 | 23249 |
| Small read durations summed, ms | 33.458 | 34.777 | 12.341 |
| Small read durations at 122.35–122.60 s, ms | 14.544 | 10.478 | 1.046 |

Gameplay excludes [120.85,121.05). The 44.878 ms frame at 122.456 s
included an 18.692 ms title wait. The matching signal came 12 us before
return. That worker finished 1,680 mip calls during the frame, spanning
15.754 ms from first to last marker. Timed acquisition and clearing
totaled 2.874 ms (individual durations truncated to microseconds).
The other work between markers requires separate attribution. No
reverse pair given the increased gameplay count and worse percentiles.
Restored baseline source and both private executables.


### Independent descriptor ownership lock stays experimental

[Local pilot](../patches/experiments/recorder-main/compat-slot-owner-keys/integration.patch)
on c5d291f8c3d271cd9a138fefc3e56ba25d4b5230 replays to
7255a90f509eb7b4683f8a18770600ddcf700087. This tests a narrow change
to [the upstream upkeep path](https://git.larpcity.xyz/larpcity/larp/commit/81733f2f).
A title worker and the upkeep thread sampled in descriptor creation
overlapped after a residency job finished. One sample showed a contended
mutex. This did not prove how much time was lost or who held the lock.
Split the slot's own key from the global registry while retaining host
stripe exclusion and the registry checks on the drain, hold and free paths.
39 targeted tests passed, including registry independence and slot freeing.

Pilot first, then control. Same 83,657-entry manifest, seed and profile.
CPU sampling off. Gameplay excludes [120.85,121.05) within 3–140 s.
No dropped events, errors or obvious corruption in sampled screenshots.
Both had the startup null-slot warning.

| Metric | Control | Split |
| --- | ---: | ---: |
| Entry ms | 513.3 | 505.4 |
| Full >35/40/50 ms | 9/3/1 | 10/5/0 |
| Gameplay >35/40/50 ms | 8/2/1 | 8/3/0 |
| Gameplay FPS | 57.89 | 57.97 |
| Gameplay 1% / 0.1% low | 35.12 / 24.98 | 34.24 / 23.99 |
| Gameplay P95 / P99 ms | 20.82 / 24.24 | 20.68 / 25.15 |
| Gameplay worst ms | 54.648 | 49.293 |
| Gameplay 54–60 FPS share | 46.60% | 47.04% |
| 116–126 s gameplay >25 / >35 ms | 32 / 6 | 42 / 6 |

The pilot's smaller maximum came with a faster 15.92 s frame. In the
targeted 122–124 s interval the maximum went from 35.829 to 49.293 ms.
No improvement in the primary count and both lows fell. No reverse pair.
Restored the instrumented baseline and verified both private binaries.


### Single mip shape lookup stays experimental

[Local pilot](../patches/experiments/recorder-main/compat-first-shape/integration.patch)
on c5d291f8c3d271cd9a138fefc3e56ba25d4b5230 replays to
3bf49c52c532c80efa9187c94c00d9c1b1283417. Resolve the first requested
view once and reserve the initial change before locking the handle table.
No new controls or cache changes. Targeted tests passed (62, four ignored).

Same warm seed, 83,657 entries, benchmark settings with bindphases and psouse.
Gameplay excludes [120.85,121.05) at 3–140 seconds. Entry is separate.

| Metric | Control A | Pilot A | Pilot B | Control B |
|---|---:|---:|---:|---:|
| Entry ms | 513.3 | 531.2 | 504.3 | 563.8 |
| Full >35/40/50 ms | 9/3/1 | 7/5/2 | 12/7/2 | 9/2/1 |
| Gameplay >35/40/50 ms | 8/2/1 | 5/4/1 | 10/5/1 | 7/1/0 |
| Gameplay FPS | 57.89 | 58.04 | 57.68 | 57.87 |
| Gameplay 1% / 0.1% lows | 35.12/24.98 | 35.10/24.56 | 33.10/23.65 | 35.96/26.67 |
| Gameplay P95 / P99 ms | 20.82/24.24 | 20.61/24.33 | 21.00/26.16 | 20.84/24.35 |
| Worst gameplay ms | 54.648 | 58.415 | 51.589 | 46.072 |
| 54–60 FPS share | 46.60% | 46.12% | 46.69% | 46.38% |

The pooled >35 ms count tied at 15. Time beyond 35 ms rose from
63.004 to 113.212 ms. The indirect execution drop warning occurred
on both pilots and the reversed control. No errors. Restore the
instrumented control. Keep the shared table optimization enabled.


### Demand-zero pages on RecorderMain stay experimental

[Local pilot](../patches/experiments/recorder-main/compat-large-read-pages/integration.patch)
adapts [the earlier experiment](../patches/experiments/mip-pages/01-demand-zero.patch)
to the shared table and residency timing tree c5d291f8c3d271cd9a138fefc3e56ba25d4b5230.
Apply only the adapted patch. Result 778c5f66af565ee184ce3e54c93bebf8bf6825e9.
The preceding diagnostic saw 174 of 2,493 calls at least 512 KiB during
a 300 ms burst on the residency worker. Their summed acquisition time
was 5.134 of 8.758 ms. Fresh committed pages on native Windows avoid
an eager clear on large misses, but first touch can move to other workers.
Keep pool hits, fall back on allocation failure and free on the last hold.
No new switches or cache changes. 65 targeted tests passed, five ignored.

Same control as the preceding reversed pair. Same 83,657-entry seed,
instrumentation and fixture configuration. Score 3–140 s excluding
[120.85,121.05) for gameplay. No errors. Both logged an indirect drop.
The pilot sampled a white transition frame. No sustained artifact observed.

| Metric | Control | Pages |
| --- | ---: | ---: |
| Entry ms | 563.8 | 501.9 |
| Full >35/40/50 ms | 9/2/1 | 10/4/2 |
| Gameplay >35/40/50 ms | 7/1/0 | 9/3/1 |
| Gameplay FPS | 57.87 | 57.79 |
| Gameplay 1% / 0.1% low | 35.96 / 26.67 | 34.01 / 24.56 |
| Gameplay P95 / P99 ms | 20.84 / 24.35 | 20.91 / 25.03 |
| Gameplay worst ms | 46.072 | 52.292 |
| Gameplay 54–60 FPS share | 46.38% | 44.43% |
| 121.05–126 s >25 / >35 ms | 18 / 1 | 25 / 3 |

The shorter entry did not carry into gameplay. These runs do not measure
page faults directly. No reverse pair. Restored the control tree and binaries.


### Private mip destinations outside the pager index stay experimental

[Local patch](../patches/experiments/recorder-main/compat-private-mip-index/integration.patch)
on c5d291f8c3d271cd9a138fefc3e56ba25d4b5230 produces
174fc2ed487c7d4bf94bc739fc5687c654d2a93c. Keep the running sequence and
storage hold for private buffers. Only skip their entries in the title
allocator's overlap index, consistently through start and cancellation.
[Original index](https://git.larpcity.xyz/larpcity/larp/commit/9a25ae90e31fe5119010c617bc2e513001e5146e).
Review endpoints returned 404. Main at 64c1b7de still indexes them.
The preceding diagnostic measured 2,493 requests in 300 ms on one worker,
3.814 ms in synchronous issue out of 33.611 ms in load phases. Indexing
is a subset of issue. No switches, shader or cache changes. 189 storage
tests, one late hold and three pipeline tests passed. Eleven ignored.

Matched warm seed, 83,657 entries, same recorder and profile in both orders.
Gameplay is 3–140 s excluding [120.85,121.05). Entry measured separately.

| Metric | Control A | Pilot A | Pilot B | Control B |
|---|---:|---:|---:|---:|
| Entry ms | 541.3 | 496.0 | 503.6 | 529.9 |
| Full >35/40/50 ms | 9/3/1 | 7/3/1 | 14/6/1 | 8/4/3 |
| Gameplay >35/40/50 ms | 7/1/1 | 5/1/0 | 12/5/1 | 7/3/2 |
| Gameplay FPS | 57.75 | 57.98 | 57.79 | 57.83 |
| Gameplay 1% / 0.1% lows | 34.23/24.95 | 35.38/26.91 | 33.34/24.16 | 33.78/24.25 |
| Gameplay P95 / P99 ms | 20.93/25.02 | 20.65/24.38 | 20.84/24.95 | 20.86/25.18 |
| Worst gameplay ms | 63.105 | 49.130 | 51.043 | 54.149 |
| Gameplay 54–60 FPS share | 46.40% | 47.07% | 46.42% | 45.90% |
| Gameplay time beyond 35 ms | 40.771 | 19.499 | 54.603 | 50.858 |

The pooled count rose from 14 to 17 despite shorter entry and smaller maxima.
The extra five spikes in the second pair occurred before 116 s. No lost events,
errors or obvious visual corruption in sampled images. Pilot B logged a dropped
indirect execution warning. Restored the control source and both executables.

All four runs exceeded 35 ms near 118 s. A separate full diagnostic at
the same point showed two distinct waits. In frame 8146 a worker completed
multiple mip jobs during a 19.181 ms title wait. In frame 8149 the title
waited 22.678 ms on semaphore 5160. The signaling worker waited 22.391 ms
on event 6876. Its setter recorded a 13.932 ms descriptor-table phase.
Five samples during that phase spanned 11.018 ms in mi_os_decommit_ex
under arena purge. Sampling does not time the entire decommit. The same
address occurred in 35 samples over the diagnostic. Investigate allocator
maintenance on the critical path separately from mip read submission.


### Earlier arena sweeps on the existing helper

[Local pilot](../patches/experiments/recorder-main/compat-early-arena/integration.patch)
on c5d291f8c3d271cd9a138fefc3e56ba25d4b5230 replays to
caa0395e6a7232aaec40a5c61b4b831a7afe5467. The underlying
[allocator tuning](https://git.larpcity.xyz/larpcity/larp/commit/e16055e6142f09899434392ccc676d0da0e12cdd)
lets any thread purge expired arenas. The existing 10 ms helper can
lose that race. With native Windows and default delay and multiplier,
have the helper sweep pending arenas every 175 ms before normal expiry.
The public mimalloc 3.7.3 API visits pending ranges even if they have
not expired, so it can increase recommits. Ordinary collection remains
available. No new switches or cache changes. Twelve targeted tests passed.

Both run orders used the same 83,657-entry seed, benchmark profile and
instrumentation. Reuse the immediately preceding pager control B as A.
Gameplay excludes [120.85,121.05) at 3–140 s. An incorrect build path
aborted a preparation before launch. Repeated with a fresh run directory.

| Metric | Control A | Pilot A | Pilot B | Control B |
|---|---:|---:|---:|---:|
| Entry ms | 529.9 | 551.0 | 513.4 | 522.6 |
| Full >35/40/50 ms | 8/4/3 | 9/6/0 | 9/2/2 | 6/4/3 |
| Gameplay >35/40/50 ms | 7/3/2 | 7/4/0 | 7/1/1 | 4/2/2 |
| Gameplay FPS | 57.83 | 57.99 | 57.85 | 57.80 |
| Gameplay 1% / 0.1% lows | 33.78/24.25 | 34.16/24.50 | 35.15/26.45 | 34.21/22.23 |
| Gameplay P95 / P99 ms | 20.86/25.18 | 20.65/25.21 | 21.02/25.17 | 20.65/24.80 |
| Worst gameplay ms | 54.149 | 48.728 | 50.133 | 100.830 |
| Gameplay 54–60 FPS share | 45.90% | 48.34% | 45.03% | 45.93% |
| Table peaks at least 1 ms | 132 | 127 | 111 | 132 |
| Last reported allocator commit MB | 1716 | 1694 | 1697 | 1704 |

The pooled >35 ms count rose from 11 to 14. Both pilots improved both lows
and reduced >50 ms frames. The reversed control had an outlier at 4.792 s.
An 80.689 ms gap between title calls had no wait attribution in the light
capture. DXGI took 0.358 ms and the nearby Reflex sleep took 3 us. Do not
attribute that outlier to decommit. Both pilots and control B logged a dropped
indirect execution warning. No errors or obvious corruption in sampled images.

Separate 116–140 s diagnostics with CPU sampling for ten seconds and full
storage timing. Excluding the same cut, >35/40/50 ms changed from 6/1/0 to
5/2/0. The longest table peak during sampling fell from 13.932 to 1.508 ms.
Resolve each binary with its own symbols. The control had 30 decommit caller
samples on the helper and five on a graphics worker. All 40 pilot samples
were on one thread with timing consistent with the helper. No sampled
graphics decommit is not proof that none occurred.

In the 36.025 ms pilot frame near 118.146 s, a 14.715 ms title wait ended
8 us after a matching semaphore signal. The sender completed 16 mip jobs
and 919 reads were issued during that wait. Their load phases totaled
10.868 ms, including 1.314 ms in synchronous issue. The first job began
before the wait. Preserve the pilot for combination work. Restore the
control for further investigation of the remaining job processing.


### Descriptor lock striping in RecorderMain

The existing [mode 2](https://git.larpcity.xyz/larpcity/larp/commit/b6c013df)
increases the hash stripe limit from 1,024 to 16,384 per large heap
(64 KiB to 1 MiB for locks). Slots retain the same exclusion guarantees.
The [#4878 proposal](https://github.com/larpcity/larp/pull/4878) also
changes descriptor copying. Only the lock setting was tested here.
Review endpoints were unavailable. No source, shader, pipeline or live
settings changed. Keep the mode in the private benchmark profile. Omit
LARP_DESCRIPTOR_STRIPES to reproduce the previous fast defaults (mode 1).
For earlier benchmark recipes in this document also omit this new line.

The earlier diagnostic sampled a texture worker contending in slot return.
This does not distinguish collisions from true same-slot exclusion.
Two matched orders used the same job timing binary, 83,657-entry
warm manifest, input and recorder settings including bindphases,psouse.
Only user.env differed. First control reused the preceding default run.
Score 3–140 seconds, excluding [120.85,121.05) for gameplay only.

| Metric | Control A | Mode 2 A | Mode 2 B | Control B |
|---|---:|---:|---:|---:|
| Entry ms | 522.6 | 510.0 | 538.2 | 522.5 |
| Full >35/40/50 ms | 6/4/3 | 4/2/2 | 11/5/2 | 12/7/2 |
| Gameplay >35/40/50 ms | 4/2/2 | 3/1/1 | 9/3/2 | 11/6/2 |
| Gameplay FPS | 57.80 | 57.91 | 57.64 | 57.61 |
| Gameplay 1% / 0.1% lows | 34.21/22.23 | 36.26/26.99 | 33.67/23.23 | 32.48/21.51 |
| Gameplay P95 / P99 ms | 20.65/24.80 | 20.68/24.10 | 21.18/25.16 | 21.03/25.46 |
| Worst gameplay ms | 100.830 | 50.542 | 55.722 | 63.683 |
| Gameplay 54–60 FPS share | 45.93% | 45.74% | 44.66% | 46.46% |
| Gameplay time beyond 35 ms | 88.601 | 20.217 | 65.558 | 93.830 |

Over 35 ms fell from 15 to 12. Over 40 ms fell from eight to four.
P95 and frame band worsened slightly in both pairs. The first control
had a 100.83 ms outlier. The pilot's 80.19 ms transition is included
in full counts. A 55.476 ms gameplay frame near 118 s remained in B.
All runs logged the intermittent indirect execution drop. No errors,
lost events or obvious corruption in the sampled images. Two stripe
and three scoring tests passed. The merged configuration reproduced
both pilot hashes. Treat this small sample as a working baseline.

### Five-minute descriptor and repeat-visit checks

Same instrumented build and profile as the short pairs. Mode 2 ran first,
then mode 1 with the same seed. For a separate mode 2 diagnostic only,
restore the original seed and replace just the 1,588-key draw history with
the control's 1,652-key output. Other configuration and executable hashes
matched. All loaded the 83,657-entry manifest. Score 3–300 seconds and
exclude [120.85,121.05) and [277.45,277.85) only from gameplay.

| Metric | Mode 2 | Mode 1 | Mode 2 revisit |
|---|---:|---:|---:|
| Entry ms | 580.2 | 531.2 | 531.0 |
| All >35/40/50 ms | 8/5/3 | 5/3/1 | 10/3/2 |
| Gameplay >35/40/50 ms | 6/3/2 | 4/2/0 | 8/2/1 |
| Gameplay FPS | 56.30 | 56.24 | 56.32 |
| Gameplay 1% / 0.1% lows | 37.53/27.16 | 37.74/29.06 | 37.06/27.31 |
| Gameplay P95 / P99 ms | 21.53/23.59 | 21.65/23.51 | 21.51/23.62 |
| Gameplay 54–60 FPS | 42.45% | 42.78% | 43.31% |
| Worst gameplay ms | 69.318 | 49.110 | 65.834 |
| Peak in 288.0–288.4 s, ms | 69.318 | 20.678 | 19.818 |
| Recorded psowait events | 19 | 18 | 5 |
| Graphics resident at startup | 5777 | 5777 | 5784 |

The short-pair reduction did not repeat in this long pair. Retain mode 2
as the working comparison only. In frame 17247 the worker made a graphics
pipeline inside a 56.163 ms first-use call. Creation from the cached blob
took 41.302 ms inside that span, versus 1.107 ms for the same blob in
the control. The pending key matched a new draw-history entry by FNV-1a.
No such wait recurred with the advanced history. These times overlap.

The first 227-list frame near 15.9 seconds took 54.973, 49.110 and
65.834 ms. Only the revisit had a psowait there (16.611 ms), followed
by a separate 26.878 ms gap between execute markers. Trace the workers
during this recurring burst before changing descriptor locking. No errors
or obvious image corruption in the sampled frames. The revisit logged
an indirect execution drop. Keep the original seed for matched tests.

### Targeted 227-list trace

Use mode 2 with the original seed. Delay capture 11 s, record for 24 s
and sample the first 10 s at a requested 500 us interval. This is a
diagnostic window, excluded from performance comparisons. One frame
exceeded 35 ms (56.239 ms at capture +4.866 s). No lost events.
Pre-DLSS queue warnings preceded the route. No logged errors or obvious
image corruption in the sampled frames.

The title spent 42.254 ms in waits and 0.501 ms in DXGI. Its longest
wait was 15.764 ms. The intermediate sender spent 15.074 ms of that
interval waiting for a graphics worker. That worker completed 18 timed
binds in the overlap, totaling 7.980 ms with 4.474 ms in pipeline work.
Fourteen first-use markers saw made pipelines. No pipeline creation wait
on that worker explains this interval. Samples include shadow range lookup
and binding. The measured binds cover only part of the interval. Avoid
attributing the entire wait to one lock or summing nested spans.

### Recheck the beginning of delayed captures

For the 11–35 s diagnostic above, pass --skip-ms 0 --end-ms 24000 to
the inspector. It starts at the delayed trigger, so its normal 3-second
trim would drop 11–14 seconds of gameplay. The complete capture had
1,322 intervals, 3/2/1 over 35/40/50 ms, including frames 1863 and
1865 (35.550 and 44.712 ms). The previous count of one applies only
to the trimmed report. Regular scores still exclude initial world entry.

Frame 1865 spent 32.797 ms in title waits. From 1,881,714 to 1,901,733
microseconds on the capture clock, the title waited on semaphore 5176.
Worker 38060 signaled it 10 microseconds before return. Across 620 mip
requests completed in this interval (142,409,728 bytes requested), 13.339
ms was spent acquiring and clearing buffers, 0.141 ms acquiring the
registration lock and 1.013 ms issuing reads. Three samples resolved
to mimalloc via ReadPool::zeroed. These are completion-based sums,
not separate additions to the frame. The first job crossed the interval
boundary. The event frame tag was still 1864. Correlate by timestamp.
The later 227-list frame is a separate case.

[Exact table reuse experiment](../patches/experiments/recorder-main/2296c035e9de44d9738899df6ef2eed1caadaa39/README.md)
did not improve the slow-frame count. Both scored arms also had a
204-list frame above 50 ms near 13.1 s. Neither had a recorded PSO
creation wait there. Their lighter logging cannot prove identical causes.

## RecorderMain large mip reads

Default Apply-RecorderMainBenchmark.ps1 replay retains 0dce4ff7.
The optional -LargeReads experiment adds the large-read adaptation of the
[original worker](../patches/experiments/recorder-main/compat-reserve/integration.patch)
and yields f01e3aacb34d6698e267b09e9e60b4dd195b2ff6. With the same read
and job timing overlays the two measured trees were c5d291f8 and
91a3c19e0770753a0a121b5064c488a312dd64b2. No shader or pipeline
identity change. No new switch. LARP_MIP_READ_REUSE=0 also disables
this reserve and changes nearby reuse, so use the control for comparisons.

In the 620-read diagnostic above, 56 reads of 684 KiB cost 5.050 ms.
The worker prepares up to 64 x 704, 32 x 1344 and 3 x 2560 KiB
(93.5 MiB payload in total, including loans). It releases idle slots
after five seconds or under pressure. The ordinary pool handles misses
and reads outside 512–2560 KiB. Only the last owner returns a loan.

Warm 4K Performance, FG off, cap 60, identical recording groups.
Run order pilot A, control A, control B, pilot B. Score seconds 3–140.
Gameplay omits the verified cut at [120.85,121.05). All four loaded
83,657 manifest entries with no logged errors or obvious image corruption.

| Metric | Control A | Pilot A | Control B | Pilot B |
|---|---:|---:|---:|---:|
| Entry ms | 509.4 | 507.6 | 506.0 | 494.3 |
| All >35/40/50 ms | 13/4/1 | 9/4/1 | 8/5/1 | 7/4/1 |
| Gameplay >35/40/50 ms | 11/2/0 | 7/2/1 | 6/3/0 | 5/2/0 |
| FPS | 57.83 | 57.71 | 57.89 | 58.02 |
| 1% / 0.1% lows | 34.00/25.12 | 34.47/24.10 | 35.17/25.92 | 35.41/26.21 |
| P95/P99 ms | 20.88/24.60 | 21.02/24.83 | 20.66/24.88 | 20.69/24.24 |
| Worst ms | 46.288 | 64.267 | 48.241 | 49.962 |
| 54–60 FPS share | 45.99% | 45.30% | 46.01% | 45.55% |
| Excess over 35 ms | 41.799 | 53.064 | 29.576 | 27.395 |

In the short comparison, gameplay >35 fell 17 to 12 across
both orders. Excess time rose from 71.375 to 80.459 ms, including
one 64.267 ms frame at 116.869 s. The frame near 15.94 s was slower
in both pilots. These trials do not prove the 13-second stall is solved.

### Five-minute check supersedes the short screen

Same settings and timing groups. Pilot first, then fresh control.
Omit only [120.85,121.05) and [277.45,277.85) for gameplay.

| Metric | Earlier control | Fresh control | Large reads |
|---|---:|---:|---:|
| Entry ms | 580.2 | 532.8 | 506.0 |
| All >35/40/50 ms | 8/5/3 | 6/2/1 | 14/9/4 |
| Gameplay >35/40/50 ms | 6/3/2 | 4/1/0 | 13/8/3 |
| FPS | 56.30 | 55.94 | 56.08 |
| 1% / 0.1% lows | 37.53/27.16 | 37.65/29.88 | 35.93/24.68 |
| P95/P99 ms | 21.53/23.59 | 21.88/23.92 | 21.79/24.08 |
| Worst ms | 69.318 | 49.096 | 53.315 |
| 54–60 FPS share | 42.45% | 43.10% | 42.14% |
| Excess over 35 ms | 66.551 | 18.201 | 96.113 |

The fresh control logged one dropped indirect command around 112 s.
Neither new capture lost events or logged errors. Screenshots showed
no obvious corruption. Even against the earlier control, the pilot had
more long frames and worse lows. Keep it experimental. The 198-list
frame at 116.87 s took 64.267 and 53.315 ms in two pilot captures.
The critical path there needs direct measurement before blaming refill.


### Checking first compute use against startup preparation

[Isolated probe](../patches/experiments/recorder-main/compat-prime-probe/integration.patch)
on c5d291f8c3d271cd9a138fefc3e56ba25d4b5230 replays to
2ca45492c79c7965538e0b4e6f4b5c04c9e62105. This replaces the native
compute priming pilot for diagnosis only. Keep first-bind exclusion intact.
Use the benchmark profile with bindphases,psouse in LARP_RECORDER_FEATURES.
For first compute calls taking at least 100 us, join psoprime to psouse
by timestamp, thread and pipeline. Columns A/B/C are the startup bind
in ns (0 if absent, minimum 1 for success), actual DIRECT list flag and
PSO address. Startup timing travels with the wrapper, not an address map.
Prepare a fresh manifest. Shader translation and PSO descriptions unchanged.

Locked release and 20 focused tests passed. Full suite deferred for this
diagnostic. Warm manifest 83,652, prepared 2,681, failures zero. Over
3–140 s there were 6/4/1 frames over 35/40/50 ms. Excluding only the
120.85–121.05 s transition gave 4/2/0, 58.04 FPS, lows 35.88/27.09,
P95/P99 20.61/24.18 ms and 46.08% in band. Entry 530.7 ms. No errors or
event loss, one indirect drop warning. No obvious persistent corruption.

All 370 slow first compute calls across the capture had already been
prepared on COMPUTE and ran on DIRECT. Frame 2105 at 15.912 s took
43.205 ms with 227 lists. Its 33 such calls totaled 13.259 ms across
threads versus 16.722 ms in startup preparation. Overlapping durations
are not additive frame cost. Missing startup coverage cannot explain
these calls. List type causality remains unproven. Control restored.


### Split queue wake chain, 110–131 seconds

Use the queue probe in [Recorder](Recorder.md#split-queue-timing), the
isolated benchmark profile and all groups. Set LARP_HANDOFF_DELAY_MS=110000
and LARP_HANDOFF_SECONDS=21. Inspect with --skip-ms 0 --end-ms 21000.
Use the delayed capture clock for the known cut at [10.85,11.05).
The 148-second warm run loaded 83,657 entries. Entry was 543.4 ms.
No errors or lost events among 14,547,343 recorded events. One indirect
drop warning during gameplay. Sampled screenshots showed no obvious
corruption. Full diagnostics perturb timings. Do not score as a baseline.

| 21 s diagnostic | Inclusive | Excluding cut |
|---|---:|---:|
| Frames | 1114 | 1108 |
| Above 35/40/50 ms | 9/4/2 | 7/2/0 |
| Average FPS | 53.09 | 53.32 |
| 1% / 0.1% low | 24.28/17.37 | 26.98/21.42 |
| P95/P99 ms | 25.08/33.07 | 24.80/32.66 |
| Worst ms | 58.613 | 47.731 |
| 54–60 FPS share | 33.39% | 33.57% |

All seven long gameplay frames had a matching signal from the same thread
for their longest title wait. Four distinct instances had substantial
residency work. Job load times below sum completions in the wait, including
nested read calls and instrumentation. They are not additional elapsed time.
Join by thread and time, since frame tags can still name the prior frame.

| Frame | Wait ms | Jobs | Load ms | Reads | Synchronous issue ms |
|---|---:|---:|---:|---:|---:|
| 8258 | 19.083 | 13 | 16.943 | 1426 | 2.437 |
| 8469 | 21.218 | 14 | 17.851 | 1811 | 2.018 |
| 8552 | 9.098 | 5 | 7.006 | 501 | 0.633 |
| 8598 | 12.225 | 3 | 8.066 | 415 | 0.648 |
| 8687 | 17.495 | 3 | 3.304 | 458 | 0.405 |

On frame 8469, 70,172,672 bytes were requested. Per-call whole-microsecond
buffer timings sum to 3.438 ms and truncate fractional time on every call.
Registration lock acquisition totaled 0.643 ms. The 21.218 ms wait ended
before A1 was first observed in the queue. Its 11.591 ms queue interval
cannot explain that earlier wait. Storage completion was not timed by issue.

Frame 7829 instead had a 25.481 ms nested event wait. Its signaling worker
spent 23.190 ms in overlapping binds, with 15.449 ms in descriptor-table
peaks and 5.287 ms in pipeline peaks from calls ending during the wait.
Frame 8596 had a 15.162 ms nested wait with a different signaling worker.
Do not remove scheduler reservation guards or attribute every stall to mips.


### Mixed small mip reads with descriptor stripes

Replay the unchanged [page stack patch](../patches/experiments/recorder-main/compat-page-mip-stacks/integration.patch)
on c5d291f8c3d271cd9a138fefc3e56ba25d4b5230 to obtain
e3311ed546722ec6d99aa01d8d7eaef209a6cbb1. No new switches or cache changes.
The earlier binary lacked current timing code. Rebuilt locked release,
four pool checks, storage pin test and native D3D12 diagnostics footprint
parity passed. Manual CPU benchmark and full regression suite deferred.
Matched profile with bindphases and psouse, identical user.env hash,
83,657 manifest entries and no event loss. One indirect drop warning
in each B run. No errors or obvious sampled image corruption.

| 3–140 s, chronological | Control A | Mixed A | Mixed B | Control B |
|---|---:|---:|---:|---:|
| Entry ms | 517.9 | 517.5 | 528.0 | 505.4 |
| Inclusive >35/40/50 ms | 9/4/1 | 11/4/1 | 10/5/0 | 6/3/2 |
| Excluding [120.85,121.05) | 7/2/1 | 9/2/0 | 8/3/0 | 5/2/1 |
| Gameplay FPS | 57.71 | 57.86 | 57.91 | 57.73 |
| Gameplay 1% / 0.1% low | 34.97/25.10 | 35.02/25.35 | 34.81/25.17 | 34.73/26.21 |
| P95/P99 ms | 21.03/24.67 | 20.73/24.47 | 21.02/24.72 | 20.84/24.92 |
| Worst ms | 57.880 | 48.820 | 48.255 | 50.091 |
| Band share | 45.27% | 45.67% | 45.61% | 44.94% |
| Excess above 35 ms | 40.871 | 35.876 | 37.857 | 29.791 |
| 227-list frame ms | 57.880 | 48.820 | 48.255 | 45.727 |
| Worst ending at 122.25–122.65 s, ms | 36.195 | 37.379 | 35.560 | 35.227 |

Both mixed runs stayed under 50 ms outside the cut. However, gameplay
frames over 35 ms rose in both orders (12 to 17 pooled), those over
40 ms rose from four to five and excess rose from 70.662 to 73.733 ms.
Neither paired 122-second peak improved. Keep experimental. Restored
and verified the control source, settings and both private executables.

### Phase 58 dispatch coverage

[Matched results and replay](../patches/experiments/recorder-main/larpcity-d1bc260a/README.md).
Apply the diagnostic-only compat-coverage/integration.patch after the bridge
on 37d02b915fc2eb1c081316e7e3cf0f0e89c7a506 to get
6c99f79bc1aa764b295ea144d056fef08517ae42. It exposes just the existing
phase counters at info level in a release build. With the switch enabled,
35 reports totaled zero reuse hits and 1,737,902 fallbacks. The coverage
pass generated its own manifest and is excluded from scoring. Do not
credit the short-pair tail gains to binding reuse. Baseline source, both
private executables and user.env restored and verified.

### Extreme gameplay lows

The route scorer appends low0.01 and tail_frames. Divide 1,000 by the
mean duration in milliseconds of the slowest ceil(N / 10,000) intervals
after filtering. A typical short run has one such frame, a five-minute
run two. Keep both the inclusive and gameplay score. Compare matching
durations and capture groups. Never substitute the 0.1% low for this value.

### RecorderMain extreme frame comparisons

All tests used the 83,657-entry seed, 4K DLSS Performance, FG off and a
60 FPS cap. Score individual intervals from +3 s, excluding the confirmed
[120.85,121.05) cut and [277.45,277.85) on long tests for gameplay.
The 0.01% low represents one frame on short runs and two on long runs.

With bindphases and psouse appended to the benchmark groups, repeat the
[early arena patch](../patches/experiments/recorder-main/compat-early-arena/integration.patch)
with two descriptor stripes. The 140-second pairs each reduced gameplay
>35 ms counts from 10 to 7 but 0.01% fell 15.41 to 14.16 and 20.45 to
17.95. Five minutes gave 56.46 FPS, 38.13/29.91/22.16 lows, 4/1/1
above 35/40/50 ms and 52.957 ms worst. The earlier five-minute direct
control had 23.03 at 0.01%. Keep the sweep experimental.

The following runs replace the recorder groups with presentation only.
Defaults refer to configuration/recorder-main-benchmark.env plus that
capture selection. Use the job timing tree unless noted. Same fixture
and independent restores. Rows are individual screens, not estimates of
repeatable benefit. Entry is separate. No logged errors or reported event
loss. Intermittent indirect drop warnings remain. No obvious persistent
corruption in sampled images. A white sample during the skinning run
cannot establish parity. No change to the active baseline.

| Mode | Entry ms | All >35/40/50 | Gameplay >35/40/50 | FPS | 1%/0.1%/0.01% | P95/99 ms | Worst ms | Band % |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| Direct A | 481.6 | 6/4/1 | 4/2/0 | 58.14 | 35.46/27.02/21.90 | 20.48/24.51 | 45.666 | 46.74 |
| Early arena | 524.4 | 11/4/3 | 9/2/2 | 57.90 | 34.53/23.97/17.11 | 20.75/24.55 | 58.446 | 46.23 |
| SUBMIT_AHEAD=1 | 518.2 | 6/2/0 | 5/1/0 | 57.95 | 35.67/26.37/20.19 | 20.59/24.12 | 49.537 | 45.31 |
| DEFER_LISTS=auto | 495.3 | 14/7/1 | 12/5/0 | 58.01 | 33.84/23.99/20.71 | 20.44/24.66 | 48.275 | 47.54 |
| DEFER_LISTS=1 and MERGE_TITLE_LISTS=1 | 453.8 | 14/7/4 | 13/6/3 | 58.45 | 25.40/6.81/1.17 | 19.31/22.93 | 853.704 | 49.37 |
| DEFER_LISTS=skinning | 515.3 | 13/8/2 | 11/6/1 | 57.84 | 32.18/19.99/10.19 | 20.71/25.26 | 98.177 | 47.04 |
| OPT_RECORD_PRIORITY=1 A | 537.2 | 6/2/1 | 4/1/0 | 58.53 | 37.05/27.86/22.30 | 19.90/23.14 | 44.850 | 47.73 |
| OPT_RECORD_PRIORITY=1 B | 479.7 | 12/4/3 | 11/3/2 | 58.27 | 33.70/20.15/11.18 | 20.25/24.20 | 89.408 | 46.91 |
| Direct B | 486.3 | 9/4/1 | 7/2/0 | 58.13 | 35.95/27.06/23.85 | 20.35/23.93 | 41.924 | 47.97 |
| Direct 300 s | 500.1 | 11/4/1 | 10/3/0 | 56.19 | 36.92/26.90/23.22 | 21.78/23.94 | 44.572 | 42.44 |

Prefix switch names with LARP_ in private user.env. Merged translation
shortened the 15.9 s burst but frame 3012 included 848.028 ms in
ExecuteCommandLists. Priority B stalled at 12.388 s. Both are excluded
from promotion, not from scoring. Five-minute direct gameplay peaks of
44.572, 41.568 and 40.519 ms occurred at 116.856, 105.086 and 15.951 s.

[Skinning pilot](../patches/experiments/recorder-main/compat-skinning-handoff/integration.patch)
applies to c5d291f8c3d271cd9a138fefc3e56ba25d4b5230 for
fac7cff0d358c7ad6bccde649e8330d596bca175. Uses the handoff policy and
test from [17d8980a](https://git.larpcity.xyz/larpcity/larp/commit/17d8980aa4a460b0b9b0787a3684439f303e3988)
with the existing phase 58 observer instead of new detours. Ordinary
blocking handoffs outside that phase stay inline. No extra unsafe code,
new cache identity or default behavior. Adds a cached mode check at
handoff. Locked release and 28 focused tests passed. Full suite deferred.
Restored the source tree and both private binaries after rejection.


### RecorderMain gameplay baseline with D3D12 background work disabled

Set LARP_D3D12_BACKGROUND=0 in the isolated benchmark profile. Remove
that line to reproduce the prior control. Keep the diagnostic group list
for targeted captures. For scoring replace it with presentation only
on both sides. This is an existing runtime option in
[host.rs](https://git.larpcity.xyz/larpcity/larp/src/commit/01d42d501e2310af5358f2f4069841a8da525b05/crates/larp-gpu/src/host.rs).
No change to live defaults, translation, quality or frame limit.

Same executable E1594CE0B36D2EE51F693AA7395BC89D323FC80C0601ACBF491A3BA903EEF6C0,
4K DLSS Performance M, 60 cap and FG off. Independent seed copies.
Prime manifests separately for each setting. Both completed 83,652
pipelines. The warm catalog held 83,657 entries for controls and 83,655
for the candidate. Exclude the seed run. Score 3–300 s outside
[120.85,121.05) and [277.45,277.85). All counts include both cuts.
The first control predates the screening runs. The reverse pair was consecutive.

| Run | Entry ms | All >35/40/50 | Gameplay >35/40/50 | FPS | 1%/0.1%/0.01% | P95/99 ms | Worst ms | Band % | 15.8–16.1 s peak ms |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| Control A | 500.1 | 11/4/1 | 10/3/0 | 56.19 | 36.92/26.90/23.22 | 21.78/23.94 | 44.572 | 42.44 | 40.519 |
| Off A | 497.4 | 6/3/0 | 4/1/0 | 56.44 | 38.45/29.78/23.04 | 21.77/23.69 | 47.983 | 44.47 | 28.297 |
| Off B | 463.4 | 10/6/1 | 8/4/0 | 55.89 | 37.66/27.60/22.15 | 22.11/23.94 | 47.132 | 43.24 | 27.871 |
| Control B | 529.6 | 9/5/2 | 7/3/1 | 56.13 | 37.19/26.51/16.42 | 21.72/23.70 | 79.293 | 42.89 | 79.293 |

Across both routes use 1000 divided by the mean of the four slowest
gameplay intervals. Control 79.293, 44.572, 42.540, 41.568 ms versus
47.983, 47.132, 43.148, 41.421 ms gives 19.23 to 22.26 FPS (+15.7%).
Gameplay >35 fell 17 to 12. Pair B had one more >35 and pair A was
slightly slower at 0.01%. The aggregate is sensitive to control B.
Both improved the recurring burst and both improved 1% and 0.1% lows.
Keep for the benchmark under the significant-gain rule. The remaining
peaks at 122.468 and 125.422 s are gameplay. No logged errors in either
candidate. Sampled screenshots showed no obvious persistent corruption.

The three-switch subset with background work disabled fell to 18.29 FPS
at 0.01%. Keep the full profile together. Background thread placement,
recording priority and the descriptor wake option remain outside it.

### RecorderMain buffer lookup reuse and the late worker handoff

Use the existing LARP_BUFFER_MEMO=1 in the isolated benchmark only. Remove it for control. This keeps buffer lookups valid across changes to textures alone, with distinct invalidation for buffers in [descriptor/stage.rs](https://git.larpcity.xyz/larpcity/larp/src/commit/01d42d501e2310af5358f2f4069841a8da525b05/crates/larp-gpu/src/descriptor/stage.rs). No changes to shaders, cache identity, rendering options or live defaults. Same executable and settings as the preceding background-work baseline. Score 3–140 seconds excluding [120.85,121.05), except All. Order on/off/off/on. Recopy the 1,588-draw seed for each arm. All loaded 83,655 manifest entries.

| Run | Entry ms | All >35/40/50 | Gameplay >35/40/50 | FPS | 1%/0.1%/0.01% | P95/99 ms | Worst ms | Band % |
|---|---|---|---|---|---|---|---|---|
| On A |535.0|6/3/0|4/2/0|58.12|35.74/27.17/22.58|20.67/25.00|44.289|47.65|
| Off A |501.3|8/5/1|6/3/1|58.10|34.91/25.27/19.60|20.61/24.86|51.008|48.16|
| Off B |519.4|5/2/0|3/0/0|58.33|36.96/29.52/28.23|20.22/23.55|35.420|49.49|
| On B |447.7|7/3/1|5/2/0|58.16|35.08/26.57/20.48|20.55/25.33|48.824|48.80|

Across 15,927 off and 15,904 on intervals use 1000 divided by the mean of the slowest ceil(N * fraction). Pooled 0.01% rose from 20.89 to 21.48 (+2.8%), >50 fell 1 to 0 and >35 stayed 9. Pooled 1% fell 35.81 to 35.40, 0.1% fell 27.17 to 26.86 and >40 rose 3 to 4. Both directions reversed by pair. Retain under the 2% provisional benchmark rule. The gain is sensitive to Off A and needs full-route confirmation. Off B was the fastest run. One indirect drop warning on On A also occurs on other profiles. No logged errors or obvious persistent corruption in sampled images.

Separate cache-learning screens with memo off, excluded from the matched comparison. Retaining eight new draw keys, three quad keys and three driver blobs yielded 5,800 resident graphics pipelines, 24.42 FPS at 0.01%, four gameplay frames above 35 ms. Carrying subsequent learned entries forward yielded 5,820 resident, 18.04 FPS and seven frames above 35 ms. The frame ending 125.439 s took 55.443 ms with 0.248 ms in Present. Five-second log buckets cannot attribute a specific pipeline wait.

In a separate detailed capture beginning at 119 s, frame 8198 (37.352 ms) waited 8.896 ms on a semaphore. Its sender waited 8.911 ms for a recording worker. Frame 8314 (36.421 ms) had the same pattern at 10.049 and 10.087 ms. The two workers signaled 8 and 9 microseconds before the sender resumed. In the corresponding worker windows, 702 and 754 indirect events including splits. Times overlap. The recorded 6.690 ms PSO wait belonged to frame 8309 (29.349 ms). Target repeated recording work in the last worker, preserving ordering. No inference of a specific shader or cause for the separate 55.443 ms frame.

### Full-route validation of buffer lookup reuse

Remove the provisional LARP_BUFFER_MEMO line. The five-minute comparison did not reproduce the short-screen benefit. Same 83,655 warm manifest entries, 5,780 resident graphics pipelines, presentation only. Score +3 to +300 s with both documented cuts separate. Each arm logged one dropped indirect execution warning and no errors.

| Run | Entry ms | All >35/40/50 | Gameplay >35/40/50 | FPS | 1%/0.1%/0.01% | P95/99 ms | Worst ms | Band % |
|---|---|---|---|---|---|---|---|---|
| Memo |487.4|7/5/3|6/4/2|56.07|36.94/26.64/18.29|21.96/24.08|55.444|43.76|
| Control |517.1|6/2/1|5/1/0|56.30|37.02/29.52/24.09|21.85/24.39|45.216|42.95|

Memo hit 53.901 ms at +5.583 s and 55.444 ms at +125.434 s. One pair measures a reversal, not proof of causality. Preserve the earlier short results for comparison.

### RecorderMain texture scheduling and indirect recording

Warm 140 s screen, presentation markers, 83,655 manifest entries. Count 3–140 s, omitting only [120.85,121.05) for gameplay. One frame determines each gameplay 0.01% low. Earlier [control and indirect pilot](../patches/experiments/recorder-main/compat-indirect-borrow/README.md). The small reads trial reuses e3311ed5. E-core trials add LARP_BACKGROUND_EFFICIENT=1. This requires at least four eligible efficiency cores. No change to the baseline.

| Profile | Entry ms | Inclusive >35/40/50 | Gameplay >35/40/50 | FPS | 1%/0.1%/0.01% | P95/P99 ms | Worst ms | Band % |
|---|---:|---|---|---:|---|---|---:|---:|
| Feed auto |506.5|8/3/1|6/2/0|58.26|35.13/26.06/20.29|20.14/24.49|49.282|49.37|
| Small reads |556.8|9/4/1|7/3/1|58.20|35.17/24.62/18.84|20.31/24.35|53.081|47.35|
| E-cores |463.4|11/5/1|9/3/0|58.11|33.75/25.22/22.20|20.48/25.92|45.050|47.16|
| Indirect plus E-cores A |523.0|3/2/0|2/1/0|58.24|36.21/28.68/24.28|20.32/23.99|41.180|48.69|
| Indirect plus E-cores B |488.7|11/6/4|9/4/3|57.71|24.60/6.63/1.12|20.62/26.13|895.177|48.60|

Earlier delayed capture at 122.564 s showed a 16.904 ms title wait. The sender processed 1,194 mip reads including 924 of 4–12 KiB and signaled 9 microseconds before return. Small read pooling alone still hit 53.081 ms at 122.163 s.

Combination B frame 8364 ended at 126.957568 s. ExecuteCommandLists occupied 873.098 ms and DXGI Present 0.324 ms. The thread cycle counter advanced 2,611,317,431 between adjacent markers 879.650 ms apart. Inspect active work or spinning inside submission. The five-second bucket logged just 28.7 ms in pipeline waits, longest 10.3 ms. Neither the nested site nor a causal link to E-core scheduling is established. Retain both captures. Control binary and fixture settings restored.

### RecorderMain baseline with split heap upload retry repair

[Upstream #1944](https://git.larpcity.xyz/larpcity/larp/commit/e211925bd6d420c9a23597552d9918cbeef161da)
clips writes that intersect an already queued prefix. With 129 overlapping
writes, a 256 KiB first allocation and an exact 4 KiB fallback, the old
implementation failed to finish after eight attempts. The patched test
checks both the two exact spans and the final bytes. The compatibility
patch only adapts the assembly test to the older Vec output. This is a
correctness fix even when no retries occur in a particular run. No evidence
identifies a split retry as the cause of the prior 895 ms incident.

Use scripts/Apply-RecorderMainBenchmark.ps1 on a clean 01d42d501 checkout.
Default replay includes the two existing recorder mip overlays and #1944,
tree 2eb6cffc3848e7825ccd66d9be6b7148a424d353. Use -RetryControl alone
to stop before #1944 at c5d291f8c3d271cd9a138fefc3e56ba25d4b5230.
Historical large-read and other control paths are unchanged. See
configuration/production.json for the ordered patch hashes. No new setting
or cache change. Keep LARP_HEAPFEED_DETACHED implicit (off).

4K DLSS Performance, FG off, 60 FPS cap, 83,655 warm entries. Exclude
world entry before +3 s and the two documented cuts. Inclusive counts
keep the cuts. Detached uses LARP_HEAPFEED_DETACHED=1.

| 140 s in order | Entry ms | Inclusive >35/40/50 | Gameplay >35/40/50 | FPS | 1%/0.1%/0.01% | P95/P99 ms | Worst ms | Band % |
|---|---:|---|---|---:|---|---|---:|---:|
| Prior control detached |509.8|6/3/1|5/2/0|58.19|35.67/27.85/22.60|20.48/24.74|44.256|49.82|
| Borrowed indirect detached |511.0|11/3/1|10/2/0|58.21|35.55/26.29/22.69|20.52/24.63|44.067|47.89|
| #1944 A |478.7|7/3/0|5/1/0|58.11|35.22/26.44/20.06|20.38/25.11|49.862|48.52|
| #1944 detached A |525.2|7/3/0|5/1/0|58.26|35.68/27.50/24.75|20.45/24.25|40.407|47.45|
| #1944 detached B |506.3|10/2/1|8/1/0|58.07|34.96/25.45/21.86|20.80/25.35|45.747|47.69|
| #1944 B |493.4|6/1/1|4/0/0|58.32|36.00/28.76/27.12|20.05/25.21|36.874|47.99|

| 300 s same profile | Earlier control | #1944 |
|---|---:|---:|
| Entry ms |517.1|485.4|
| Inclusive >35/40/50 |6/2/1|6/2/1|
| Gameplay >35/40/50 |5/1/0|4/0/0|
| FPS |56.30|56.39|
| 1%/0.1%/0.01% |37.02/29.52/24.09|37.98/30.39/26.44|
| P95/P99 ms |21.85/24.39|21.81/23.92|
| Worst gameplay ms |45.216|37.884|
| Band % |42.95|44.47|

The two slowest gameplay frames were 37.884 and 37.771 ms. Including
transitions, #1944 measured 20.91 FPS at 0.01%. Profile hashes matched.
One full run per arm cannot establish the effect size. The reversed
short test isolated detached staging only. It increased the total over
35 ms from 9 to 13. No visible persistent corruption in sampled images.
The same indirect drop warning appeared in both full runs. No logged errors.
Locked release and 66 heapfeed tests passed. Four manual or hardware tests
were ignored. Full workspace and supplemental suites were deferred.

### RecorderMain list-local upload lookup

Keep the [merged lookup series](https://git.larpcity.xyz/larpcity/larp/commit/1251fe6380b05404bccccc3797083deb4cb99fee)
on the private benchmark branch after #1944. Upstream merge 1f63cc061
identifies #1894. The live pull ref had unrelated CI work at 94ee00023
and the web review was unavailable. Archive the original 989b83495 to
1251fe638 diff for provenance alone. The two bridges in configuration/production.json
replay from 2eb6cffc3848e7825ccd66d9be6b7148a424d353 to
ec67a0576a598c18541fe4ae4a1a20cdc8931dbc (timed pilot), then
f4fef2024e735be5d1993c12aebda655c4d65cb8 (Safe Mode and manual).
Use -UploadControl on scripts/Apply-RecorderMainBenchmark.ps1 for the
previous #1944 source. -RetryControl still stops before #1944.

The default remembers the last searched address and first matching index
or miss for this command list. A new allocation invalidates that answer.
A cut keeps the index and places the copy again. The previous shadow and
memo APIs remain. Set LARP_UPLOAD_BLOCK_LOOKUP=0 in user.env to force
linear searches on restart. Safe Mode does this automatically. Both sides
retain the new buffer reference handling, so this tests lookup alone.
The switch is runtime-only. Editing draw.rs required a fresh warm manifest.
Exclude the seed run. Scored arms loaded 83,659 entries with 5,780 resident
graphics pipelines. Retain fixed 4K DLSS Performance and 60 FPS with FG off.

| Run | Entry ms | Inclusive >35/40/50 | Gameplay >35/40/50 | FPS | 1%/0.1%/0.01% | P95/P99 ms | Worst ms | Band % |
|---|---:|---|---|---:|---|---|---:|---:|
| 140 off A |498.1|8/3/1|6/1/0|58.11|35.93/27.42/23.31|20.41/24.11|42.900|48.18|
| 140 on A |518.0|7/1/1|5/0/0|58.23|35.59/27.77/25.47|20.28/24.68|39.262|49.18|
| 140 on B |484.7|6/3/1|4/1/0|58.21|36.02/27.66/24.38|20.58/24.30|41.023|47.63|
| 140 off B |499.5|9/3/1|8/2/0|58.11|35.66/26.21/24.02|20.71/24.27|41.624|48.61|
| 300 on |463.9|6/1/1|5/0/0|56.18|37.59/29.38/25.28|21.80/23.78|39.798|43.89|
| 300 off |521.1|7/3/1|5/1/0|56.46|38.46/29.65/24.35|21.68/23.36|43.078|43.14|
| 300 final on |458.8|5/2/1|4/1/0|56.17|38.25/29.95/23.25|21.90/23.61|47.670|43.84|

Score from 3 s, excluding only [120.85,121.05) and [277.45,277.85)
for gameplay. Pooling both short orders, 15,897 off and 15,926 on,
lows moved from 35.76/26.74/23.66 to 35.80/27.72/24.84. Frames over
35 ms fell from 14 to 9 and over 40 ms from 3 to 1. Keep the paired gain
under the 2% rule. The five-minute effect remains uncertain. The final
0.01% low trails the prior #1944 run and was 20.08 including cuts.
All four final gameplay outliers ended at 122.401–127.254 s, including
47.670 ms at 125.430 s with 0.225 ms in DXGI. Of 16,650 gameplay frames,
5,094 were faster than the band, 7,299 within, 4,257 slower.
No logged errors or obvious persistent corruption in sampled images.
The existing indirect drop warning recurred on off B, 300 off and final.
Locked builds, 66 GPU checks and 83 Safe Mode tests passed. Two GPU
tests marked ignored. Full workspace and supplemental suites deferred.

### Single mip lookup after upload lookup reuse

Revisit the [earlier experiment](../patches/experiments/recorder-main/compat-first-shape/integration.patch)
on the upload lookup baseline. The [new patch](../patches/prod/2119bcc8b4f37c0d38536d11d53da2a1b0ca0df3/compat-recorder-main/integration.patch)
gets the full chain length from the requested view's original layout and
allocates the first change slot before locking the mip table. Ownership,
store lookup, publication, cache identity and image settings stay unchanged.
The default replay ends at 3e3109de9168ef57327429cf82819fa6187255a8.
Use -ShapeControl for f4fef2024e735be5d1993c12aebda655c4d65cb8.

Warm 4K DLSS Performance, FG off, 60 cap, 83,659 manifest entries,
presentation markers only. Score 3 to 140 or 300 seconds. Exclude only
[120.85,121.05) and [277.45,277.85) for gameplay. Reused the same-seed
default allocator run for control A. Other trials intervened before A.

| Metric | Control A | Shape A | Shape B | Control B | Prior 300 | Shape 300 |
|---|---:|---:|---:|---:|---:|---:|
| Entry ms |472.9|510.4|490.1|495.9|458.8|526.5|
| Gameplay >35/40/50 ms |4/2/0|3/1/0|5/1/0|7/1/1|4/1/0|3/1/0|
| Gameplay FPS |58.21|58.24|58.30|58.19|56.17|56.05|
| 1% / 0.1% / 0.01% lows |36.07/27.50/23.01|35.91/28.05/22.75|36.10/26.65/21.78|35.22/25.80/18.86|38.25/29.95/23.25|38.12/29.69/23.34|
| P95 / P99 ms |20.45/24.18|20.50/24.58|20.29/23.90|20.55/24.40|21.90/23.61|22.03/23.71|
| Worst gameplay ms |43.455|43.948|45.908|53.030|47.670|46.138|
| 54–60 FPS share % |48.93|48.33|45.70|47.75|43.84|43.52|

Pooling 15,924 control and 15,942 patched gameplay intervals, lows rose
from 35.634/26.539/20.729 to 35.987/27.329/22.258. Both pairs reduced
frames over 35 ms (11 to 8 total). The slowest two frames determine the
pooled 0.01% low. The full route showed little change in that low and
slower startup. Including cuts, Shape 300 had 4/2/1 and 20.10 at 0.01%.
At 125.415 s the 46.138 ms frame spent 0.246 ms in DXGI. Attribution
requires worker timing. The existing indirect drop warning recurred in
both B runs and Shape 300. No logged errors or obvious corruption in
sampled screenshots. Locked release and 180 mip checks passed, 16 ignored.
Full workspace and supplemental suites deferred for this private benchmark.

Separate screens with a 2 s allocator purge delay and upstream #1887
each had six gameplay intervals over 35 ms versus four for control A.
Their 0.01% lows were 21.93 and 20.14. Neither is enabled.

### Graphics-only startup binds after mip shape reuse

[Adaptation](../patches/prod/594bcb97f9373eb38404d11cf30affcb318b5ff0/compat-recorder-main/integration.patch) of the earlier guarded pilot. Before publication
on native Windows NVIDIA, record the root and pipeline on a private unsubmitted
DIRECT list only for retained graphics pipelines during warmup with no
requests. Preserve the gameplay first-bind guard and the original fallback.
No new runtime setting. The changed pipeline source needs a fresh manifest.
Default tree 7cf0ad7c62d107468fafd01bb786a4aed75dc220. Use -PrimeControl
to replay 3e3109de9168ef57327429cf82819fa6187255a8.

In the 122–128 s baseline trace, one worker spent 19.131 ms in eight slow
first graphics SetPipelineState calls. The title waited 18.941 ms during
overlapping work. The total of all workers is not frame time. Pilot
instrumentation recorded 46 slow first pipeline calls versus 66. This
was the pilot manifest creation run, so use only for diagnosis.

Same scoring as above with presentation only. Use the latest prior 140 s
shape run as A. Diagnostic runs intervened. Seeds match except for the
per-build manifests (83,659 versus 83,652 entries, both made 83,652).
A short runner rejected 308 s before launch. Used the long runner instead.

| Metric | Control A | Prime A | Prime B | Control B | Control 300 | Prime 300 |
|---|---:|---:|---:|---:|---:|---:|
| Entry ms |490.1|469.4|470.9|467.6|526.5|517.9|
| Gameplay >35/40/50 ms |5/1/0|1/1/1|6/3/0|9/4/0|3/1/0|3/1/0|
| Gameplay FPS |58.30|58.32|58.09|58.15|56.05|56.04|
| 1% / 0.1% / 0.01% lows |36.10/26.65/21.78|37.20/28.88/19.93|34.64/25.39/21.12|33.79/24.17/20.20|38.12/29.69/23.34|36.39/29.61/24.83|
| P95 / P99 ms |20.29/23.90|20.22/23.76|20.46/25.38|20.61/25.63|22.03/23.71|21.97/24.41|
| Worst gameplay ms |45.908|50.187|47.350|49.513|46.138|40.543|
| In band % |45.70|48.36|48.71|48.05|43.52|44.28|

Retain for fewer hitches in both short pairs (14 to 7) and smaller full
route extremes. Pooled short lows moved from 34.824/25.300/20.960 to
35.718/26.815/20.505. The 0.01% effect reversed on the long run and
the 1% low fell. The result needs repetition. Including cuts, Prime 300
had 5/2/1, 56.03 FPS and lows of 36.04/28.24/21.06. Excluding cuts,
125.407 s took 39.997 ms, including 0.220 ms in DXGI. The two other
gameplay hitches were at 122.493 and 122.553 s. Startup primed 5,772
graphics pipelines with zero bind failures. No logged errors or obvious
corruption in sampled images. Indirect drop warnings recurred in short
runs and queue waits during pilot manifest creation. Three focused guard
and eligibility tests and three pipeline source tests passed. Full
workspace and supplemental tests deferred for the private benchmark.

### Whole-buffer references on the graphics warmup baseline

[Experiment](../patches/experiments/recorder-main/compat-whole-references/integration.patch)
on 7cf0ad7c62d107468fafd01bb786a4aed75dc220 gives
51f43669efffc1cd28814f7fd9c11ca518206164. Keep it out of default replay.
For the grouped pass from [LarpCity #861](https://git.larpcity.xyz/larpcity/larp/commit/dec845b42497ad45a6bc388917202ee25e62c4c8),
count whole-copy references instead of updating two range trees. Fed and
mirrored copies keep their bounds. Rebuild exact ranges from the slots if
an individual snapshot is requested. The initial version failed that check.
After repair, 31 tests passed and three were ignored in each mode.
Locked release built. Full regression and five-minute trial deferred.
No new switches. Changed draw source required a fresh pipeline manifest.

In the 122–128 s diagnostic, the longest recorded stage setup went from
9.844 to 7.167 ms. CPU samples included the range trees, shadow release
and rebuilding the held set. They do not assign the entire delay to one
operation. No events lost. Both diagnostic runs generated a manifest.
Use the separate presentation-only warm runs for comparison. Both builds
made 83,652 pipelines. Their manifests contained 83,652 and 83,654 entries.
Score 3–140 s excluding only [120.85,121.05) for gameplay.

| Metric | Control A | Pilot A | Pilot B | Control B |
|---|---:|---:|---:|---:|
| Entry ms |520.7|507.0|507.0|489.9|
| Inclusive >35/40/50 ms |5/2/2|9/6/0|10/5/2|9/3/0|
| Gameplay >35/40/50 ms |3/1/1|7/4/0|8/3/1|7/2/0|
| Gameplay FPS |58.12|58.20|57.91|58.24|
| 1% / 0.1% / 0.01% lows |34.92/27.19/19.06|35.60/25.27/21.95|34.45/24.29/17.42|35.13/26.09/20.63|
| P95 / P99 ms |20.43/25.42|20.61/24.18|20.95/24.53|20.25/24.79|
| Worst gameplay ms |52.463|45.565|57.401|48.465|
| 122.3–122.7 s peak ms |52.463|36.036|34.616|48.465|
| In band % |48.28|49.32|47.61|49.59|

Both pairs improved the target interval but worsened the 0.1% low and
total gameplay counts over 35 and 40 ms. Pilot B frame 8352 ended at
124.467 s. ExecuteCommandLists took 42.544 ms inside 57.401 ms with DXGI
at 0.287 ms. No such gameplay call over 10 ms in the controls. Only
15.25 million thread cycles elapsed over the surrounding 50.423 ms.
The light capture cannot distinguish blocking from descheduling.
No logged errors or obvious corruption in sampled screenshots. Queue wait
and dropped indirect warnings in the diagnostic pilot. Baseline restored.


### Material constant reuse on the graphics warmup baseline

Archive the first-parent binary Git diff of [LarpCity 66c4c9d28](https://git.larpcity.xyz/larpcity/larp/commit/66c4c9d2800867f7687d9bb0cebcfd87d2d13167).
It includes the pick-watch correction in 4110304e5. The standalone adaptation keeps
the single-word lookup and registers the runtime switch in the manifest tests.
Only the isolated benchmark profile opts into LARP_MATERIAL_CONSTANTS=1.
Omit it for same-build controls. Use -MaterialControl and omit it to reproduce
the previous source. Fast dirty binding is required. Existing constant slots can
update only affected host words on an eligible retained bind. Full binding still
handles invalidations. No new shaders. The new build created a fresh manifest,
then all six measured runs loaded the same 83,659 entries and made 83,652 pipelines.

4K DLSS Performance, 60 FPS cap, FG off. Score 3–140 or 3–300 seconds.
Gameplay excludes [120.85,121.05) and [277.45,277.85) only. The first four runs
used reversed order, followed by one long pair. Lows use mean duration of
the slowest rounded-up frame count. Each short 0.01% low is a single frame.

| Metric | Off A | On A | On B | Off B | On 300 | Off 300 |
|---|---:|---:|---:|---:|---:|---:|
| Entry ms |542.7|462.3|492.4|508.2|492.6|551.7|
| Inclusive >35/40/50 ms |8/3/1|5/2/1|6/2/1|5/4/2|6/3/1|7/3/1|
| Gameplay >35/40/50 ms |6/1/0|4/1/0|5/1/0|4/3/1|4/1/0|5/1/0|
| Gameplay FPS |58.28|58.17|58.17|58.26|56.29|56.44|
| 1% / 0.1% / 0.01% lows |35.83/27.08/21.27|35.39/26.80/20.02|36.08/27.61/24.98|35.74/26.55/19.49|38.54/29.96/22.96|38.00/29.46/22.83|
| P95 / P99 ms |20.32/23.77|20.34/24.24|20.59/24.45|20.32/23.89|21.83/23.64|21.82/23.89|
| Worst gameplay ms |47.006|49.951|40.033|51.319|47.558|48.173|
| In band % |49.07|48.33|48.23|48.68|44.41|44.77|

Across equal route durations, gameplay frames over 35 ms fell from 15 to 13,
over 40 from 5 to 3. The reversed short pair had one more frame above 35 ms
with reuse. Retain for the combined tail improvement with a small average FPS
cost. The full-route 0.01% gain was just 0.13 FPS. The worst gameplay frame
in both long runs was near 125.4 seconds, with Present under 0.4 ms.
No logged errors or obvious corruption in sampled screenshots. Dropped
indirect warning on both short controls and the long enabled run.

### Adaptive retention of unused streamed textures

Enable LARP_KEPT_BY_NEED=1 in the isolated benchmark profile on the
24 GB RTX 4090. Omit it for the control. Leave LARP_KEPT_MIPS_MB unset
because it overrides the policy. This existing upstream option keeps
unused textures within the streaming budget with headroom for incoming
work. The commit and card pressure guards still apply. See
[upstream mips.rs](https://git.larpcity.xyz/larpcity/larp/src/commit/01d42d5/crates/larp-gpu/src/mips.rs).
No code, shader, manifest or live configuration change. Do not extrapolate
these numbers to cards with smaller budgets.

Use the material baseline release and presentation-only recording. The
83,659-entry warm manifest, draw history and cache seed matched. Order was
adaptive A, control A, control B, adaptive B, then adaptive 300. The prior
material-enabled 300-second capture is the long control. Score from 3 s,
excluding only [120.85,121.05) and [277.45,277.85) from gameplay.

| Metric | Control A | Adaptive A | Control B | Adaptive B | Control 300 | Adaptive 300 |
|---|---:|---:|---:|---:|---:|---:|
| Entry ms |490.4|469.4|508.3|469.8|492.6|488.7|
| All >35/40/50 ms |8/4/1|3/2/1|9/4/1|3/3/1|6/3/1|6/1/1|
| Gameplay >35/40/50 ms |6/3/0|1/1/0|7/3/0|1/1/0|4/1/0|5/0/0|
| Gameplay FPS |57.92|58.28|58.20|58.22|56.29|56.49|
| 1% / 0.1% / 0.01% lows |34.26/25.50/21.25|37.44/29.72/23.69|35.55/25.29/20.99|37.38/29.57/23.63|38.54/29.96/22.96|38.94/30.08/27.07|
| P95 / P99 ms |20.94/25.63|20.33/23.62|20.61/24.18|20.49/23.75|21.83/23.64|21.68/23.27|
| Worst gameplay ms |47.050|42.210|47.633|42.317|47.558|37.544|
| Peak within 350 ms of 125.4 s |47.050|32.988|47.633|42.317|47.558|36.327|
| In band % |48.48|49.12|49.28|48.10|44.41|45.22|

Short gameplay counts over 35 ms fell from 13 to 2. The long adaptive
run added one frame above 35 ms but reduced total time beyond 35 ms
from 22.300 to 5.746 ms. With transitions included the worst frame
rose from 52.467 to 76.646 ms and the 0.01% low fell from 20.00 to
17.51 FPS. Sampled peak dedicated memory rose from 10,475 to 15,301 MB.
Presentation markers cannot count avoided reads. No recorded errors or
visible corruption in sampled screenshots. One dropped indirect warning
in control A and both long runs. The 1% low and in-band goals remain open.

## Split lighting and water on RecorderMain

The benchmark replay applies upstream 70e4c9267 then fe2037a15 after
material constants. Use -SchedulerControl to reproduce the prior tree.
The first carries the mirror lighting constant buffer across workers.
The second disables the hooks during safe starts. Both are application
changes with no shader or pipeline identity change. The benchmark
profile enables LARP_REA_SCHED=1. Omit that line for the matched control.
Keep presentation-only instrumentation for scoring. No live overrides.

Five-minute gameplay from 3 s, excluding the same two confirmed cuts.
A and B used the previous binary in opposite orders. C used the two
fixes above, scheduler first, same seed and 83,659 manifest entries.

| Metric | Off A | On A | Off B | On B | Off C | On C |
|---|---:|---:|---:|---:|---:|---:|
| Entry ms |488.7|497.9|463.4|486.3|523.5|504.5|
| All >35/40/50 ms |6/1/1|7/3/1|12/8/0|7/3/1|8/4/0|10/4/1|
| Gameplay >25 ms |63|53|101|49|75|61|
| Gameplay >35/40/50 ms |5/0/0|5/1/0|10/6/0|5/1/0|6/2/0|8/2/0|
| FPS |56.49|56.66|56.31|56.25|56.23|56.12|
| 1% / 0.1% / 0.01% lows |38.94/30.08/27.07|40.01/30.76/25.56|37.02/27.22/23.60|39.65/30.54/23.33|38.56/29.14/21.71|38.79/28.42/22.23|
| Worst ms |37.544|41.882|42.703|46.183|49.116|45.194|
| P95 / P99 ms |21.68/23.27|21.51/22.86|21.77/23.95|21.97/23.30|21.84/23.44|21.97/23.34|
| In band % |45.22|45.82|43.84|45.56|43.55|45.51|

Retain for fewer frames above 25 ms in each pair and higher 1% lows.
The extreme tail remains mixed. Including cuts C fell from 21.05 to
19.23 FPS at 0.01%. C had no logged errors or obvious corruption in
sampled images. Off C warned about dropped indirect execution. Mirror
rendering still needs dedicated visual confirmation.

In six captures, 7 of 39 gameplay frames above 35 ms coincided with
a title-requested history reset and 11 more occurred two frames later.
Each recorded 53 reset markers. These mark workload changes, not proof
of an upscaler stall. Retain these frames in the gameplay score.

## RecorderMain mesh history

Replay with scripts/Apply-RecorderMainBenchmark.ps1. Use -MeshHistoryControl
for the protected scheduler without this change. Both arms use the same
benchmark environment with presentation markers only for scoring.
This local startup-only predictor adds at most 320 hints for materials
with a mesh drawn previously, a pixel shader used no more than eight
times and an exact drawn state within 24 recipes. Immediate neighbors
already have their own policy. Hints never seed new hints. The existing
commit and card guards still decide residency. No new switch or shader
translation change. The pipeline source fingerprint changes, so generate
a separate warm manifest before comparing with the same draw history.

A worker waited 17.388 ms on a graphics pipeline before signaling the
worker that unblocked submission. Another capture with one additional
draw key stalled 48.160 ms on a different pipeline. Never use the latter
history for scoring. At 121–130 s the longest pipeline wait went from
17.388 to 2.150 ms in the pilot diagnostic, which also built the new
manifest. Treat that as diagnostic evidence only.

| Five-minute warm route | Scheduler | Mesh history |
|---|---:|---:|
| Entry ms |504.5|525.1|
| Manifest entries / resident graphics |83659 / 5777|83655 / 5994|
| All >35/40/50 ms |10/4/1|7/2/2|
| Gameplay >35/40/50 ms |8/2/0|5/0/0|
| Gameplay FPS |56.12|56.70|
| 1% / 0.1% / 0.01% lows |38.79/28.42/22.23|40.04/30.27/26.36|
| P95 / P99 ms |21.97/23.34|21.54/22.97|
| Worst gameplay ms |45.194|39.177|
| In band % |45.51|45.96|

Both arms made 83,652 pipelines. Start scoring at 3 seconds and report
the two previously confirmed cuts separately. Including cuts the 0.01%
low fell from 19.23 to 18.26 FPS. No capture loss, errors or obvious
corruption in the sampled images. Pilot logged a dropped indirect
execution. One warm pair cannot establish repeatability.

### Reversed warm confirmation

Mesh history ran first, then the scheduler-only control. Same warm
manifests, matching draw seed, presentation markers and exclusions as
above. Both completed without lost events or logged errors. Both logged
one dropped indirect warning. No obvious corruption in sampled images.

| Five-minute warm route | Scheduler B | Mesh history B |
|---|---:|---:|
| Entry ms |511.0|564.5|
| Manifest entries / resident graphics |83659 / 5780|83655 / 5994|
| All >35/40/50 ms |6/4/2|6/4/1|
| Gameplay >35/40/50 ms |5/3/1|4/2/0|
| Gameplay FPS |56.15|56.22|
| 1% / 0.1% / 0.01% lows |38.61/27.35/16.98|40.00/31.42/23.84|
| P95 / P99 ms |21.91/23.33|21.93/23.22|
| Worst gameplay ms |69.388|42.078|
| In band % |45.46|45.33|

Retain the predictor. Counts above 35 ms fell in both orders, from
13 to 9 combined. Above 40 ms they fell from 5 to 2. The control's
69.388 ms interval at 4.807 s counts as gameplay. Even comparing just
the burst near 125.3 s, the peak fell from 48.379 to 42.078 ms.
Including cuts, the 0.01% low rose from 14.42 to 19.59 in B.
Both pilot runs cleared the gameplay FPS and low thresholds, but
entry was slower in both and the frame-band target remains unmet.

### Native async compute and recording workers on mesh history

Use the preceding mesh history tree, 83,655-entry warm manifest, 1,588-key
draw history and presentation markers. The [recording worker plan](https://git.larpcity.xyz/larpcity/larp/src/commit/01d42d501e2310af5358f2f4069841a8da525b05/apps/larp/src/subrender.rs)
disables title async compute above five recording workers. For Native set
LARP_SUBRENDER_WORKERS=5 and LARP_ASYNC_COMPUTE=1 in private user.env.
For Sync use five and 0. Control uses the default eight with async disabled.
No cache or shader change. The native setting leaves the title switch alone.
These presentation captures do not quantify concurrent GPU execution.

Warm 3–140 s, 4K DLSS Performance, 60 FPS cap, FG off. Order A control,
A native, Sync, B native, B control, with other experiments between the
first two. The known car-to-poolside cut moved earlier with five workers.
Report all intervals, the original fixed exclusion [120.85,121.05), and a
secondary comparison excluding [reset - 70 ms, reset + 130 ms) for the
unique view reset in [120,121) only. All other resets and early gameplay
hitches count. One interval determines each 0.01% low.

| Metric | Control A | Native A | Sync | Native B | Control B |
|---|---:|---:|---:|---:|---:|
| Entry ms |505.7|595.5|651.1|590.9|498.9|
| Cut marker seconds |120.923|120.803|120.784|120.825|120.941|
| All >35/40/50 ms |7/2/1|3/1/1|8/4/2|6/2/1|6/3/1|
| Fixed >35/40/50 ms |6/1/0|3/1/1|8/4/2|6/2/1|4/2/0|
| Fixed 0.01% low |22.40|17.47|16.33|16.54|22.84|
| Aligned >35/40/50 ms |6/1/0|2/0/0|7/3/1|5/1/0|4/2/0|
| Aligned FPS |58.81|58.66|58.49|58.62|58.79|
| Aligned 1% / 0.1% / 0.01% |39.06/27.83/22.40|37.47/30.10/25.66|36.29/25.69/17.74|35.78/27.24/21.33|39.09/28.70/22.84|
| Aligned P95 / P99 ms |19.34/22.35|19.73/23.54|20.02/24.30|19.72/24.76|19.47/22.51|
| Aligned worst ms |44.645|38.965|56.354|46.884|43.790|
| Aligned in band % |49.27|47.21|48.21|46.83|48.89|
| 125–128 s >35 ms |4|0|3|1|3|

The target burst improved in both orders. Over the full gameplay window
Native B had one more long frame than Control B. Both native passes lost
1% low and worsened P99. Keep eight as control and retain native async
for combination testing. Native A logged a dropped indirect execution
warning. No errors, dropped capture events or obvious visual corruption
in the sampled images. Settings restored.

In a separate six-second diagnostic on the control, a title wait of
18.544 ms ended after its sender waited for two workers. The second
worker spent 17.783 ms across eight slow graphics pipeline binds before
signaling. The graphics queue showed an 18.603 ms gap. At the next
burst the final sender waited 6.325 ms for a worker preparing ray-tracing
builds. The following GPU lists took 8.980 and 5.731 ms. Times overlap.

### Five-worker native compute with recording priority

Use [the isolated comparison profile](../configuration/recorder-main-benchmark.env)
with presentation events alone when scoring. Add LARP_SUBRENDER_WORKERS=5,
LARP_ASYNC_COMPUTE=1 and LARP_OPT_RECORD_PRIORITY=1 together to the
mesh history control above. Remove these three lines to reproduce the
previous benchmark. Five workers leave room for the title's compute
contexts. The priority switch raises title command-list recording threads
to HIGHEST. Keep dynamic scheduling on. No changes to live defaults,
render quality, frame cap, code, shader or pipeline identity.

The 121.1–125 s native passes had about 47 timed submission calls per
frame, 5.87 and 6.22 ms in total, compared with 19 and 4.13 ms on
eight-worker control B. Adding LARP_SUBMIT_AHEAD=1 reduced the native
call total to 2.20 ms but disabled inline prefixes and left a 35.99 FPS
1% low and 22.67 FPS 0.01% low. Leave it off. A separate GPU timing
capture with that worker saw 36.56 ms of title waits in a 41.05 ms
interval. It was not scored against the presentation-only runs.

The two short priority passes had four gameplay frames above 35 ms each,
0 and 1 above 40 ms, 36.23/38.20 FPS 1% lows and 25.21/23.74 FPS
0.01% lows with the same cut alignment as the preceding section.

The five-minute repeats below use the preceding eight-worker recordings
as historical controls, not a fresh interleaved quartet. Both priority
passes used an identical executable and settings hash. All loaded the
83,655-entry warm manifest. Score 3–300 s. For aligned rows only, use the
same first-cut rule as above and keep [277.45,277.85) fixed. No other
resets are excluded. Each 0.01% low uses the slowest two intervals.

| Five minutes | Control A | Control B | Priority A | Priority B |
|---|---:|---:|---:|---:|
| Entry ms |525.1|564.5|588.2|626.7|
| Cut marker seconds |120.905|120.864|120.876|120.797|
| All >35/40/50 ms |7/2/2|6/4/1|2/1/1|2/1/1|
| Fixed >35/40/50 ms |5/0/0|4/2/0|1/0/0|2/1/1|
| Fixed 0.01% low |26.36|23.84|28.64|20.51|
| Aligned >35/40/50 ms |5/0/0|4/2/0|1/0/0|1/0/0|
| Aligned average FPS |56.70|56.22|56.93|56.50|
| Aligned 1% / 0.1% / 0.01% |40.01/30.27/26.36|39.93/31.20/23.84|39.90/32.73/28.64|39.53/31.88/28.89|
| Aligned P95 / P99 ms |21.54/22.97|21.93/23.22|21.42/22.97|21.78/23.22|
| Aligned worst ms |39.177|42.078|37.295|35.071|
| Aligned in band % |45.96|45.33|44.49|44.18|

Keep this as the isolated hitch baseline. The aligned count fell from
nine to two, and the all-frame count from thirteen to four. Priority B's
62.44 ms interval ended at 120.808 s, before the old fixed cut. Entry
and band share regressed, and both 1% lows fell slightly below 40.
These goals remain open. Both logged queue warnings before DLSS, including
unmet memory waits. A logged one indirect execution drop near the cut.
No logged errors, dropped recorder events or obvious corruption in the
30-second image samples. The samples cannot rule out brief artifacts.

### Additional verified cuts and material-run screen

The historical results above retain their original exclusions. Independent
screenshots place visible edits at the second and third camera resets in
the sequence around 121, 125 and 127 seconds. For this route use the
three actual reset timestamps below, in seconds after DLSS. For each,
pass [timestamp minus 0.070, timestamp plus 0.130) to route_score as
described in Multiple confirmed transitions. Append [277.45,277.85)
only for the 300-second runs. Keep the full result. Do not infer a
transition from a slow frame or automatically exclude other camera resets.

| Warm run | Material pilot | Restored baseline | Baseline A | Baseline B |
|---|---:|---:|---:|---:|
| Route seconds |3–140|3–140|3–300|3–300|
| First reset |120.799665|120.796047|120.876032|120.797451|
| Second reset |125.220516|125.187026|125.259735|125.190297|
| Third reset |127.031826|126.998258|127.084077|127.007402|
| Entry ms |621.1|616.0|588.2|626.7|
| Full >35/40/50 ms |16/11/10|4/1/1|2/1/1|2/1/1|
| Full 0.01% low FPS |9.06|15.35|18.39|20.51|
| Gameplay >35/40/50 ms |14/9/9|1/0/0|0/0/0|1/0/0|
| Gameplay FPS |58.34|58.83|56.95|56.52|
| Gameplay 1% / 0.1% / 0.01% |28.76/11.08/9.06|38.32/31.28/26.23|40.28/33.47/30.81|39.77/32.24/28.89|
| Gameplay P95 / P99 ms |19.61/24.70|19.29/23.38|21.41/22.93|21.78/23.21|
| Gameplay worst ms |110.357|38.128|32.532|35.071|
| Gameplay in band % |46.68|47.26|44.52|44.20|

The [isolated material-run experiment](../patches/experiments/recorder-main/compat-material-runs/integration.patch)
applies to 81baf38f2925fa128433fd68f7bcae50f70000f4 and reproduces
867b01bb6fabdc6ecf3c3b663c8061c6e72a8e6e. No production replay change.
It adds up to 160 startup hints for runs of at least four recipes with
the same mesh and pixel, at most 16 pixel uses and four consecutive
actual draws within 32 recipes. Card and commit limits remain in effect.
No new flags or in-frame work. The pipeline source fingerprint requires
its own warm manifest. Replay, six focused tests and locked release build
passed. No full regression suite for this rejected experiment.

The diagnostic saw no repeat of the previous 10.388 ms wait on the
target key. Another key took 16.124 ms. The presentation-only warm
pilot primed 6,135 graphics pipelines versus 5,992 on the restored build.
Nine consecutive frames took 70–110 ms before the second cut. The log
reported just 1.0 ms waiting for pipelines in that reporting window.
This screen cannot attribute the burst to residency. Do not promote.
Both warm runs had a dropped indirect warning and no logged errors.
The slowest contiguous five seconds of the two full baseline runs ended
at 230.414 and 210.263 seconds (46.48 and 45.37 FPS after exclusions).

### RecorderMain packed index lease and matched control

The [bounded reader](../patches/experiments/recorder-main/compat-packed-lease/integration.patch)
is a standalone experiment on 81baf38f2925fa128433fd68f7bcae50f70000f4.
Apply with git apply after the mesh history step. Its SHA-256 is
9930BF9D9214D074286A03C2AD39ED7013B2BD461639626C0C18C0EAE1CA7198.
The resulting tree is ea545bf609f1c1f45d8510cbe893065472813095.
Adapted from [the earlier lease](../patches/prod/de28c58fcacf14a6a1acd98688f34eb3ef2049f7/01-live-piece.patch)
based on [#6285](https://github.com/larpcity/larp/pull/6285).
The historical discussion was unavailable (HTTP 451). Upstream
[c510659d9](https://git.larpcity.xyz/larpcity/larp/commit/c510659d9)
covers uploads. Here the header and both packed-record paths use the
piece identity, including the fallback when scratch is borrowed. Keep
the newer constant-buffer write check. Hold mapping before piece state,
bound the copy to 4096 bytes, and reject stale owners under the lease.
No new unsafe block, shader change or runtime switch. Prime a new
pipeline manifest for the changed source identity.

In two diagnostic windows from 116.5 to 124.5 seconds, the baseline
made 111372 kernel calls for 111372 reads and the pilot made six for
111054 reads. No failed reads or lost events. Inclusive worker totals
were 58.703 and 16.693 ms. Kernel time is nested. This does not imply
42 ms off a single frame. During the baseline's 9.787 ms title wait
at 117.83 s, the last matching signaling worker spent 5.869 ms in
bind stage setup. Samples there included dropping a held set and
adding a span. The packed reads target a different path.

For the following presentation-only results use the preceding confirmed
cuts and the additional visually verified exterior-to-interior cut near
15.8 s. For each of the four reset times omit only intervals ending in
[reset - 0.070, reset + 0.130) seconds. Add [277.45,277.85) on long
runs. Retain all other resets. Full counts start at 3 s.

| Warm route | Control 140 | Lease 140 | Lease 300 | Control 300 |
|---|---:|---:|---:|---:|
| Reset 1 s |15.751744|15.799370|15.764776|15.766436|
| Reset 2 s |120.796047|120.856307|120.799841|120.819958|
| Reset 3 s |125.187026|125.249968|125.206980|125.209568|
| Reset 4 s |126.998258|127.069586|127.024108|127.043343|
| Entry ms |616.0|614.6|626.5|597.1|
| Full >35/40/50 ms |4/1/1|4/2/1|5/2/1|2/2/1|
| Full 0.01% FPS |15.35|16.29|19.11|20.31|
| Gameplay >35/40/50 ms |1/0/0|1/0/0|3/1/0|0/0/0|
| Gameplay FPS |58.84|58.85|56.57|56.55|
| Gameplay 1% / 0.1% / 0.01% |38.53/31.93/26.23|39.25/31.31/25.89|38.88/31.02/25.59|38.78/31.52/29.53|
| Gameplay P95 / P99 ms |19.28/23.35|19.24/22.64|21.69/23.43|21.68/23.52|
| Gameplay worst ms |38.128|38.618|41.398|34.081|
| In band % |47.25|47.34|44.58|44.22|

Control 140 is the earlier restored run. Both long runs used the same
warm seed with build-specific manifests (83653 vs 83655 entries).
Both logged a dropped indirect execution warning, no errors and zero
failed startup binds. Sampled images showed no obvious corruption.
Keep the reader available for combinations. Both 0.01% comparisons
favored control. The long pilot's 41.398 ms frame ended at 4.532 s,
outside the packed read diagnostic. No causal attribution from that pair.
Replay, locked release, four packed-index and 26 piece tests passed
(one shared test, two ignored piece tests). Full suite deferred for
this experimental change.


### RecorderMain inline pairs of buffer views

Default isolated replay now includes [the local span patch](../patches/prod/ffcb504b0155aac0acd6d0ecbe1d73218b160da4/compat-inline-span-pair/integration.patch).
Use scripts/Apply-RecorderMainBenchmark.ps1 -SpanPairControl to stop at
81baf38f2925fa128433fd68f7bcae50f70000f4. Earlier controls keep their
original trees. The patch produces 3cc683e7b50043a35b94721d375c1344a76bab0e.
Keep the existing benchmark environment. There is no new switch.
A change to draw.rs needs a new pipeline manifest.

The 117.85 s binding samples above included adding ranges. This follow-up
to [the heap pass](https://git.larpcity.xyz/larpcity/larp/commit/dec845b42497ad45a6bc388917202ee25e62c4c8)
keeps exact counts for two ranges without allocating trees. Merge equal
endpoints on promotion to a third range. No change to locks, pointer
lifetimes, submission order, shader output or held set identity. No new
unsafe code. Unlike the earlier whole-reference experiment, every span
always has exact bounds.

Run cargo test --release --locked -p larp-gpu --lib span_counts_cost --
--ignored --nocapture as one command. Four alternating pairs, median
of medians for 6400 owners with two distinct views, 1.953 to 0.286 ms.
For twelve views one arm was slower in one pair and faster in three.
This synthetic saving cannot be subtracted from gameplay frames.

Warm 4K DLSS Performance, FG off, 60 FPS cap, presentation markers only.
Use the four reset-relative intervals and long-only cut described above.
Order was pilot A, control A, control B, pilot B, pilot long, control long.
The two builds loaded manifests of 83652 and 83655 entries and each made
83652 pipelines with zero failed startup binds. No logged errors or obvious
corruption in sampled screenshots. Both short controls and the long control
reported a dropped indirect execution warning.

| Metric | Control A | Pilot A | Control B | Pilot B | Control 300 | Pilot 300 |
|---|---:|---:|---:|---:|---:|---:|
| Reset 1 s |15.767087|15.804724|15.784811|15.755020|15.760796|15.804191|
| Reset 2 s |120.799088|120.837255|120.834586|120.790937|120.812831|120.843069|
| Reset 3 s |125.191038|125.243724|125.224809|125.174946|125.195140|125.230956|
| Reset 4 s |127.022198|127.066781|127.046344|127.003094|127.033601|127.053078|
| Entry ms |626.3|577.5|602.4|659.8|615.9|622.6|
| Inclusive >35/40/50 ms |7/3/1|6/3/1|8/6/2|7/3/1|3/2/1|3/2/1|
| Inclusive 0.01% FPS |17.88|17.06|14.88|15.93|18.03|19.10|
| Gameplay >35/40/50 ms |3/1/0|1/1/0|4/3/1|5/2/0|1/0/0|2/1/0|
| Gameplay FPS |58.80|58.68|58.75|58.82|56.59|56.96|
| Gameplay 1% FPS |37.49|37.79|36.40|38.25|39.61|40.22|
| Gameplay 0.1% FPS |28.93|29.53|27.17|27.17|32.15|32.77|
| Gameplay 0.01% FPS |21.82|22.68|19.39|21.06|27.27|26.17|
| Gameplay P95/P99 ms |19.32/23.37|19.72/23.50|19.52/23.94|19.29/22.82|21.57/23.24|21.33/22.92|
| Gameplay worst ms |45.840|44.084|51.568|47.481|39.545|40.639|
| In band % |48.20|47.45|47.39|47.43|44.62|44.68|

Keep for further comparisons under the 2% rule. The short 0.01% lows
rose 3.9% and 8.6%, but the long low fell 4.0%. That statistic uses
one frame per short run and two per long run. The 1% low rose in every
comparison. No confirmed >35 ms improvement across pairs. The long
pilot still had 40.639 ms at 4.605 s and 35.779 ms at 122.268 s.
The slowest five seconds rose from 45.88 to 46.64 FPS.
Both full index replays, locked optimized build and 29 focused picks
tests passed. Three manual benchmarks were ignored by the suite and
span_counts_cost ran separately. Full release validation remains pending.

## Direct graphics heap uploads on the inline range baseline

Same 84E5B4BC2D8C executable prefix, 83,652-entry seed, 4K DLSS
Performance, FG off, 60 FPS cap and presentation recording. A comparison
uses the previous spanPair300 control. B reverses the running order.
Only the pilot enables the existing LARP_FEED_DIRECT=auto switch.
The heapfeed log confirmed mapped card memory. No translation change.
Use the same four reset-relative windows and long-only interval above.

| Metric | Control A | Direct A | Direct B | Control B |
|---|---:|---:|---:|---:|
| Entry ms |622.6|592.3|689.6|555.9|
| Inclusive >35/40/50 ms |3/2/1|6/2/2|32/22/17|7/3/2|
| Inclusive 0.01% FPS |19.10|18.47|2.49|6.41|
| Gameplay >35/40/50 ms |2/1/0|2/1/1|28/20/16|3/2/1|
| Gameplay FPS |56.96|56.27|55.79|56.50|
| Gameplay 1% FPS |40.22|39.28|25.59|37.94|
| Gameplay 0.1% FPS |32.77|30.73|7.48|22.59|
| Gameplay 0.01% FPS |26.17|22.49|2.49|6.78|
| Gameplay P95/P99 ms |21.33/22.92|21.83/23.35|21.97/24.79|21.67/23.25|
| Gameplay worst ms |40.639|53.122|431.994|251.548|
| In band % |44.68|44.28|44.58|44.27|

Keep automatic direct heap uploads out of the baseline. Both short
0.01% comparisons improved (26.79 to 28.78 and 22.99 to 24.80 FPS),
but both long comparisons regressed. All 16 gameplay frames above
50 ms in direct B ended between 226.08 and 230.40 s. Inspect that
section with submission and scheduler evidence. Direct A frame 7999
and control B frame 14688 spent 46.718 and 225.966 ms respectively
inside ExecuteCommandLists. Relative to the preceding same-thread
marker, only 11,054,843 and 2,976,132 cycles accrued. This suggests a
wait or descheduling. Presentation markers alone cannot name the
dependency. The direct B worst frame spent 426.467 ms outside timed
calls and should be investigated separately.

### RecorderMain background processing on the inline binding baseline

Use LARP_D3D12_BACKGROUND=1 in the private comparison profile. This
supersedes the earlier disabled setting on this baseline only. Leave
LARP_BACKGROUND_QUIET unset. No executable, shader or live changes.
Use presentation,psouse for replication. Both arms used executable
84E5B4BC2D8CA56DD252DE684EE017950AF1348D4ED7E508BFE9943F7408F99D
and the same cache seed with their own warm manifests (off 947977d9a9356577,
on c3d6c10e97d8a4b8). Both made 83,652 pipelines. Exclude the initial
manifest creation pass. Run order was on/off then off/on.

| Metric | 140 off | 140 on | 300 off | 300 on |
|---|---:|---:|---:|---:|
| Initial window peak ms |664.8|594.6|546.5|633.3|
| Full >35/40/50 ms from 3 s |9/3/1|7/2/1|5/1/1|5/2/2|
| Full 0.01% low FPS |18.36|16.02|19.65|12.64|
| Worst cut ms |54.475|62.408|62.431|101.713|
| Gameplay >35/40/50 ms |7/2/0|3/0/0|3/0/0|2/0/0|
| Gameplay FPS |58.74|58.86|56.88|56.66|
| 1% low |36.47|39.79|40.04|40.20|
| 0.1% low |27.41|29.81|32.39|32.27|
| 0.01% low |23.78|25.79|26.08|27.94|
| P95/P99 ms |19.33/24.17|19.47/22.65|21.48/23.02|21.39/23.07|
| In band % |47.27|47.28|43.83|43.86|
| Pipeline binds at least 1 ms, 3–7 s |125|28|123|32|

Gameplay uses the four confirmed cuts aligned to each run and the
additional 277.45–277.85 s window on long runs. The 0.01% tail contains
one or two frames. Both pairs improved that gameplay low by over 7%
and reduced early slow binds by over 73%. The full-route tail worsened
at transitions in both pairs. Keep that cost visible. No failed binds or
logged errors. Both long runs reported a dropped indirect execution.
No obvious corruption in sampled screenshots. The frame-band goal is open.

### Large-read reserve under limited available RAM

Private inline-binding baseline 3cc683e7b50043a35b94721d375c1344a76bab0e
with background work enabled. The pinned recorder-main-large-reads patch
from configuration/production.json applied unchanged to that tree, yielding
5810e32241c2a2d679c815cf8299eb6f732f00df. Release replay, two reserve
tests and the manifest test passed. Both captures used the same 83,679-entry
manifest. Neither lost events. This was a diagnostic, not a scoring pair.

| Seconds 7–14 after initialization | Control | Reserve pilot |
|---|---:|---:|
| Physical memory available, 28 samples each (MiB) |580–887|292–791|
| Eligible read sizes |599|602|
| Ready slots used |0|0|
| Longest frame ms |27.786|37.300|
| Total acquisition time in seconds 12–14 (ms) |16.512|24.369|

The worker requires 2 GiB available RAM. Zero ready hits and all samples
below that threshold mean there is no measured reserve benefit to score.
Preserve the guard. A 2 MiB acquisition on the signaling worker lasted
4.166 ms in the pilot, with 3.58 million thread cycles between adjacent
markers. The wall time includes any blocking or preemption. It cannot all
be attributed to clearing memory. Buffer times sum rounded microseconds
across workers and do not represent serial frame cost. Pilot startup also
reported an unmet memory wait and a held submission before pipeline warmup
finished. No logged errors or failed binds. Restored the control.

The preceding copy-linger probe (upstream #1598) used the same warm manifest
on both five-minute runs. Boat FPS over seconds 195–251 fell from 51.60 to
51.19, frames over 20 ms rose from 1,214 to 1,284 and gameplay 0.01% low
fell from 27.94 to 26.43. Keep the default on this NVIDIA system.

### RecorderMain even pacing with generation off

In the isolated comparison profile use LARP_EVEN_PACING=1. The existing
[frame clock](https://git.larpcity.xyz/larpcity/larp/src/commit/01d42d501e2310af5358f2f4069841a8da525b05/crates/larp-gpu/src/frame.rs)
waits a full interval after a late tick instead of immediately catching up.
Leave LARP_FRAME_RATE=60, Reflex on, frame generation off, 4K DLSS Performance M.
No new code, spin, cache invalidation or live override. Remove the line
for control. Recheck the default when rebasing.

The short screen improved the strict band from 47.28 to 48.34% and reduced
gameplay frames over 35 ms from three to two. The single worst gameplay
interval rose from 38.771 to 41.220 ms. Use the longer test to decide.

Five-minute order below. Off A is the earlier poolControl300 run. The
last three runs were consecutive. All four launch logs differ in listed
LARP variables only by this setting. Each loaded 83,679 entries from the
same manifest. Use presentation,psouse. Count from 3 s to 300 s, separate
the four view resets near 15.8, 120.8, 125.2, 127.0 s by [-70,+130) ms
and the established 277.45–277.85 s window. Include cuts in the all row.
The 0.01% low uses the two slowest gameplay intervals in each run.

| Metric | Off A | On A | Off B | On B |
|---|---:|---:|---:|---:|
| Entry ms |662.5|613.9|652.6|647.0|
| All >35/40/50 ms |5/1/1|5/2/2|8/5/1|5/2/1|
| Gameplay >35/40/50 ms |1/0/0|0/0/0|5/2/0|1/0/0|
| FPS |56.92|56.49|56.99|56.89|
| 1% low |41.04|39.90|40.23|40.51|
| 0.1% low |33.10|31.92|30.35|32.89|
| 0.01% low |28.28|29.18|22.33|28.37|
| P95/P99 ms |21.20/22.76|21.46/23.08|21.30/22.80|21.29/22.92|
| Worst ms |35.908|34.475|48.869|35.566|
| 54–60 FPS band % |44.17|46.21|42.97|45.93|

Keep for the gameplay tail and band gains in both long comparisons.
Small event counts mean the magnitude is uncertain. Averages were
slightly lower and P99 slightly higher in both runs. On B's one gameplay
spike was at 141.808 s. The strict band remains below target. Both on
runs had one indirect execution drop warning, no logged errors, no failed
binds and no obvious persistent corruption in sampled images.

### Bounded catch-up after a late frame

RecorderMain benchmark only. Apply after the inline span pair. Use
-WakeControl to replay its parent. This is a local change to frame.rs,
related to [upstream even pacing](https://git.larpcity.xyz/larpcity/larp/commit/918fca6007e6900fd152d8e9045f880b134d701a).
LARP_FRAME_WAKE_ANCHOR=1 limits catch-up to 100 microseconds when
LARP_EVEN_PACING=1, a cap is active and frame generation is off. Leave
unset or use 0 for existing behavior. The existing late reset still applies.
No additional waits, shader or pipeline changes. The switch is runtime-only.
The new executable needed its own manifest. Discard the seed run and
use the same 83,675-entry manifest for both switch values. Revisit if
upstream changes its pacing clock.

Same 4K DLSS Performance M, 60 FPS, FG off. Recorder groups presentation
and psouse. Short order on then off, long order off then on. From 3 s,
exclude 70 ms before through 130 ms after each of four view resets near
15.8, 120.8, 125.2 and 127 s, plus 277.45–277.85 s on long runs.
Raw counts include transitions. Entry measured separately.

|Metric|140 off|140 on|300 off|300 on|
|---|---:|---:|---:|---:|
|Entry ms|668.9|653.6|626.3|663.9|
|Raw >35/40/50 ms|7/4/3|7/5/1|9/4/1|6/3/2|
|Gameplay >35/40/50 ms|2/1/0|3/2/0|6/2/0|3/2/1|
|FPS|58.52|58.09|56.50|56.06|
|54–60 FPS %|49.30|82.21|45.81|68.36|
|1% low|38.67|39.10|39.03|39.01|
|0.1% low|30.50|28.58|29.40|29.39|
|0.01% low|24.93|22.42|22.86|18.97|
|P95/P99 ms|19.91/22.96|19.44/22.53|21.40/23.16|21.46/23.35|
|Worst ms|40.115|44.597|45.615|56.865|

Keep for cadence by request. The worst one or two gameplay intervals
regressed. The 300 s on run's two worst ended at 4.183 and 119.505 s.
No logged errors or failed binds. Indirect execution drop warnings
persisted in three runs. No obvious persistent corruption in screenshots.
21 targeted frame and manifest tests passed. No full suite for this pilot.

### Isolating pipeline waits from texture read stalls

On the bounded wake baseline compare wakeDiag119 and wakeRevisit119.
These are diagnostic windows from 116 to 126 seconds, including cuts.
Use the same executable, warm manifest and restored seed. For the second
run only, carry over drawn-pipelines.txt from the first. Never seed a
scored arm with its competitor's output. Set LARP_HANDOFF_DELAY_MS=116000
and LARP_HANDOFF_SECONDS=10. Use recorder groups presentation, storage,
wakes, submission, shaders, bindphases, psouse, rtprep, rtbuild, memory,
mutexes, locks, runnable, recording, descriptors, pipelinebind,
dispatchsample, listlinks, cpu, scheduler, indirect and packedreads.

|Returned-to-returned intervals|Original history|Learned history|
|---|---:|---:|
|Draw keys|1588|1598|
|Recorded events / lost|7881894 / 0|7880272 / 0|
|In-window psomake / psowait|5 / 2|0 / 0|
|Intervals|474|470|
|FPS|47.43|47.11|
|P95 / P99 ms|28.204 / 36.107|27.720 / 36.478|
|Frames over 35 / 40 / 50 ms|5 / 2 / 1|6 / 2 / 1|
|Worst ms including cut|68.528|67.062|

All five psomake key hashes matched the ten additions using the same
FNV-1a as record_pending. At +8.596 s a 7.503 ms psowait on worker
49680 overlapped a 9.396 ms title wait. Its matching semaphore 5176
was signaled 7 us before return. This was outside the original 119.505 s
incident, which did not recur. Do not infer that a five-second maximum
explains any particular frame.

On the original history thread 34840 had 0.840 and 4.583 ms acquisitions
of 16 KiB inside a 14.507 ms title wait. It signaled semaphore 5172
11 us before return. On revisit thread 8732 had 0.529 and 7.938 ms
acquisitions of 28 KiB inside a 20.894 ms title wait. It signaled
semaphore 5180 7 us before return. Use timestamps across the return
boundary, since the producer still carries the preceding frame number.
The mip event measures ReadPool::zeroed as a whole. It cannot distinguish
a pool miss, heap work, clearing, or time off CPU. Separate these on
slow requests before changing pool capacity. No draw history changes
adopted. No dropped events, failed warm binds or logged errors.

### Read allocation and commit screen

Use the optional recorder acquisition patch on the wake baseline for
the 116–126 s diagnostic only. Keep the 1588-key seed. Same groups as
wakeDiag119. Original allocator versus MIMALLOC_PAGE_COMMIT_ON_DEMAND=0
in the isolated user.env. Verbose allocator output confirmed zero on
the diagnostic arm only. The baseline preserves LarpCity's
[on-demand policy](https://git.larpcity.xyz/larpcity/larp/src/commit/01d42d501e2310af5358f2f4069841a8da525b05/apps/larp/src/main.rs).
No tuning applied to the live launcher.

|Diagnostic including cuts|Default|Commit full pages|
|---|---:|---:|
|Events lost|0|0|
|Fresh / reuse / lock unavailable|7887/1936/0|7933/1861/0|
|Fresh allocation total ms|39.040|31.207|
|Reuse clear total ms|1.822|2.323|
|FPS|46.85|47.47|
|P95 / P99 ms|29.25/36.68|27.96/32.00|
|Frames >35/40/50 ms|6/2/1|1/1/1|

In mipClockSeed119 frame 8365 the title waited 19.278 ms on handle 5160.
Thread 32500 signaled 8 us before return. It recorded 787 requests,
0.0447 ms lookup, 0.6418 ms fresh and 0.1126 ms reused. A sample between
requests resolved to _mi_os_commit_ex on this worker. A sample does not
establish the length or allocation responsible. Frame boundaries can split
a residency job. No evidence of pool lock contention in either window.

Switch back to the unmodified wake benchmark executable, presentation
and psouse only. Order eager then control. Same transition masks as above.

|140 s warm|Default|Commit full pages|
|---|---:|---:|
|Entry ms|656.9|673.2|
|Raw >35/40/50 ms|3/1/1|6/4/1|
|Gameplay >35/40/50 ms|0/0/0|3/2/0|
|FPS|58.17|57.87|
|54–60 FPS %|82.48|80.96|
|1% / 0.1% / 0.01% lows|40.52/30.68/28.79|38.75/27.82/20.39|
|P95 / P99 ms|19.29/22.42|19.83/22.93|
|Worst gameplay ms|34.736|49.041|
|Last allocator commit MB|1705|1855|

Reject for the workload. No reversed confirmation warranted. The pilot
logged an indirect execution drop warning. No logged errors, failed warm
binds, recorder losses or obvious persistent corruption in screenshots.
The diagnostics remain available separately. No shader changes.
