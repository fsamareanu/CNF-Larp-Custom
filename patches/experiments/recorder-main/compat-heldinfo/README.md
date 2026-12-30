# Buffer identity during cross-queue dependency checks

Local working candidate on [01d42d5](https://git.larpcity.xyz/larpcity/larp/commit/01d42d501e2310af5358f2f4069841a8da525b05).
[Review 1447](https://git.larpcity.xyz/larpcity/larp/pulls/1447) defers
Touch construction, a path already present in the source. Its comments
endpoint returned 404. This patch changes the cost when the set is needed.

Title samples during long ExecuteCommandLists calls included Touch::of
following individual shadow owners for the buffer and fed flag. Capture
both immutable values at first insertion into each hold map. Keep the
same Arc and its retirement and refresh boundaries. No pointer is
dereferenced through the stored integer. Read mutable fed bounds at
submission as before. Costs two extra words per map entry on x64 and
a buffer read at insertion. No new unsafe code, flags or cache changes.

Apply integration.patch to RecorderMain ea358b217efc2bccdfdb56046d177e74e6f5b72f
for 50d874dcfa8641ef70e5600685b833c9557d76ef or after the combined
[mesh and ramp control](../compat-meshpairs/README.md) 327e56356abc0133752e9b784bc5f9a6a818d4e0
for 7e6ab229a90b680076cb203f86d3c2cd4d1bcbc2.

    cargo test --locked -p larp-gpu --lib -- held_copy a_list_holds held_set early_feed_range flight_touch touch_orders live_fed_ranges

18 passed. Same initial warm history, 4K DLSS Performance, 60 cap, FG and
debug off, full recorder, seconds 3–140. Submission is P95 of the total
title ExecuteCommandLists time by completion frame. Timings in ms.

| Arm | >35/40/50 | FPS | 1% / 0.1% | P95 / P99 | Submit | Worst | Entry |
|---|---|---|---|---|---:|---:|---:|
| Earlier control A | 13/3/1 | 56.57 | 31.56/22.36 | 22.55/27.18 | 6.108 | 78.35 | 513.58 |
| First patch A | 17/7/3 | 57.08 | 31.25/21.26 | 22.24/27.11 | 9.033 | 60.87 | 537.39 |
| Control B | 18/10/3 | 56.53 | 30.08/19.93 | 22.35/27.55 | 6.125 | 67.99 | 527.29 |
| Patch B | 8/3/2 | 56.61 | 31.35/22.63 | 22.61/27.85 | 5.604 | 67.73 | 580.33 |
| Patch C | 14/7/3 | 56.60 | 30.74/20.88 | 22.26/27.36 | 5.561 | 68.21 | 531.67 |
| Control C | 18/6/5 | 56.51 | 30.26/20.09 | 22.52/27.45 | 5.871 | 60.04 | 505.05 |

The first screen used an earlier control. Its 10–40 s submission
slowdown did not recur with the same executable. The next four runs
in sequence reduced counts over 35 ms from 36 to 22, over 40 from
16 to 10 and over 50 from 8 to 5. All six give 49 to 39 over 35 ms.
Keep for isolated follow-up. World entry was slower in all comparisons.
The two confirmation patch runs still had a 68 ms spike near 121 s.
This is neither a vanilla comparison nor five-minute certification.

### Combined residency screen

Replaying compat-pairlead after this patch produced tree
858bb2c5d5b3e6c3da409f5431cd52907309a23b. The two pipeline loads
disappeared and the peak near 121 s fell to 55.58 ms. Across 7,760
intervals the combined run still had 18/9/3 frames over 35/40/50 ms,
56.65 FPS, 30.49/20.22 FPS lows, 22.30/27.84 ms P95/P99,
67.27 ms worst and 499.84 ms entry. All 28 targeted tests passed.
Do not promote the combination. Restored the buffer-only executable.
