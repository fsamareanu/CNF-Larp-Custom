# Split lighting scheduler screen

[Upstream mirror constant fix](https://git.larpcity.xyz/larpcity/larp/commit/70e4c9267450d4bd0a197cb9ca9a84f4b1ceabd5)
by marcatomorendo. Original full-index Git export applies unmodified
to c5d291f8c3d271cd9a138fefc3e56ba25d4b5230, producing
497c353310dd044c669a39cbacf635291e6849e8. No separate adaptation.
Review endpoint returned 403. Includes checked call-site validation and
copies the missing 16-byte lighting constants across split contexts.
No changes to pipeline descriptions or translation. Require the supported
executable and successful scheduler preflight. Preserve all dependency waits.

Use the benchmark profile with bindphases,psouse appended and set
LARP_REA_SCHED in private user.env. Identical locked binary in both runs.
60 subrender and 83 Safe Mode tests passed. Full suite deferred for this
experimental comparison. Both loaded the same 83,657-entry manifest,
eight recording workers, async compute off, 4K DLSS Performance, FG off.
One indirect drop warning per arm, no errors, no recorder loss or obvious
persistent corruption in sampled images. Mirror-specific parity unverified.

| 3–140 seconds | Off | On |
|---|---:|---:|
| Entry ms | 503.6 | 506.5 |
| Over 35/40/50 ms inclusive | 9/5/1 | 8/7/4 |
| Excluding [120.85,121.05) | 8/4/0 | 7/6/3 |
| FPS | 57.62 | 58.70 |
| 1% / 0.1% lows | 34.12/24.90 | 35.12/20.87 |
| P95/P99 ms | 21.17/25.23 | 19.59/23.04 |
| Worst gameplay ms | 47.264 | 74.054 |
| Band share | 44.65% | 48.08% |
| Excess over 35 ms | 41.306 | 117.065 |

At 15.93 s the burst grew from 227 to 230 lists and 47.264 to 69.614 ms.
Summed admission peaks increased from 5.254 to 18.664 ms and pipeline
peaks from 22.335 to 61.067 ms. These overlap across threads. No missing
A2 reported through 7,500 frames. A single pair cannot establish causality.
Keep experimental because the extreme tail worsened. Isolate lighting-only
translation before combining changes. No deployment.
