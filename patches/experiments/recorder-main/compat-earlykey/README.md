# Compute bind eligibility screen

Standalone experiment for [01d42d5](https://git.larpcity.xyz/larpcity/larp/commit/01d42d501e2310af5358f2f4069841a8da525b05).
Related [#424](https://git.larpcity.xyz/larpcity/larp/pulls/424) covers
broader fast binding. The review comments endpoint returned HTTP 404.
No external patch imported.

At 121 s, follow the title's semaphore back to the thread waiting on
the worker event. Use the wait ending at the worker's compute burst,
which is not necessarily the frame's longest wait. Count bindprobe
records from that worker within the wait, excluding binds >=100 us.
With one sample in 61, the sum of sampled durations times 61 estimates
the time in short compute binds. Do not add that estimate to the wait.

| Capture | Worker wait ms | Samples | Table peaks | Estimated short binds ms |
|---|---:|---:|---:|---:|
| meshplusC | 15.581 | 160 | 108 | 8.29 |
| heldinfoB | 18.016 | 193 | 135 | 8.91 |
| heldinfoC | 17.757 | 184 | 142 | 7.94 |
| heldleadA | 19.747 | 194 | 129 | 8.25 |

A dirty or empty compute slot cannot hit. Check the existing immutable
stage exclusions before collecting a key. If excluded, perform the
full bind without reading generations for an unusable snapshot. Keep
the previous invalidation, diagnostics, first-use behavior and checks
for reusable slots. No new switch. The cost of the key itself was not
measured separately. Changes to draw.rs require a fresh manifest.

Apply integration.patch to RecorderMain ea358b217efc2bccdfdb56046d177e74e6f5b72f
for 51cc9dc3aea8404fe149b38152f044e0179692fd or the heldinfo control
7e6ab229a90b680076cb203f86d3c2cd4d1bcbc2 for the measured stack
3749eb9771cccad98d845c55971363ccc75af304.

    cargo test --locked -p larp-gpu --lib -- fast_bind tablefill draw_bind owed standing transient_

## Decision

Rejected after one warm screen. 54 tests passed, 2 ignored by the
suite. Locked release build succeeded. Manifest loaded (83,652 entries).
At 4K DLSS Performance with FG off, 3–140 s after initialization:

| Arm | >35/40/50 ms | FPS | 1%/0.1% | P95/P99 ms | Worst ms | Entry ms |
|---|---:|---:|---:|---:|---:|---:|
| heldinfoB | 8/3/2 | 56.61 | 31.35/22.63 | 22.61/27.85 | 67.73 | 580.33 |
| heldinfoC | 14/7/3 | 56.60 | 30.74/20.88 | 22.26/27.36 | 68.21 | 531.67 |
| earlykeyA | 21/9/3 | 56.66 | 29.76/18.74 | 22.31/27.79 | 78.06 | 489.57 |

In frame 7989 the 16.480 ms compute handoff included 166 short bind
samples (about 7.01 ms extrapolated). The two pipeline jobs began
after that handoff. They overlapped each other, ending 0.54 ms and
6.94 ms before a separate 18.726 ms worker wait completed. An earlier
22.937 ms title wait started after the previous DXGI marker and was
tagged with frame 7988. Include both frame identifiers when tracing
this interval. The short bind estimate improved but route results did
not justify a confirmation pair. Restored the heldinfo tree and binary.
