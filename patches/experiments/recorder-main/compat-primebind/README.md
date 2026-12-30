# Rejected experiment: recording a first graphics bind during warmup

[Base](https://git.larpcity.xyz/larpcity/larp/commit/01d42d501e2310af5358f2f4069841a8da525b05).
Local patch. No matching prebind change in the fetched review subjects.
Ten captures near 121 s had 45–50 slow first gameplay binds totalling
12.9–19.1 ms of overlapping worker time, including runs without PSO creation.

On native NVIDIA Windows, try one SetPipelineState on a fresh, unsubmitted
direct list for each retained historical or predicted graphics pipeline
before publication during hold. No draws, no allocator reset or GPU submission.
The real draw keeps the first-bind lock. No new setting. Each attempt costs
a list and allocator. The normal path continues on a creation or Close error.
The recorder still counts first gameplay binds, excluding startup attempts.

Apply integration.patch to RecorderMain ea358b217efc2bccdfdb56046d177e74e6f5b72f
for tree 866bb9ab1b1841e04800989067f288ee1795ae8b or to the combined
[mesh and ramp control](../compat-meshpairs/README.md) 327e56356abc0133752e9b784bc5f9a6a818d4e0
for 8eef81746cfaf4a81ba06f6f9d7c99769ea76b45. Re-prime the matching
manifest. 33 targeted tests passed.

    cargo test --locked -p larp-gpu --lib -- prime_resident first_bind mesh_pair_residency card_ceiling drawn_pipeline_residency commit_guard ramp loaded_ promotion

Same warm seed, 4K DLSS Performance, FG and debug off, 60 cap, 3–140 s.

| Variant | >35/40/50 ms | FPS | 1% / 0.1% | P95 / P99 ms | Worst ms | Entry ms |
|---|---|---|---|---|---|---|
| Combined | 13/3/1 | 56.57 | 31.56/22.36 | 22.55/27.18 | 78.35 | 513.58 |
| Prime | 11/10/3 | 56.48 | 30.12/19.58 | 22.46/27.87 | 70.70 | 578.47 |

3,054 binds succeeded, zero failed. Summed slow first gameplay binds in
the 121 s frame went from 16.843 to 15.461 ms. Excess time over 35 ms
rose from 84.064 to 142.227 ms. Reject on the screen and restore control.
Both frames also loaded the same two graphics PSOs, absent in seed draw
history and outside adjacent pixel prediction. The same pair occurred
in two earlier peaks. Neither job alone explains the full stall.
