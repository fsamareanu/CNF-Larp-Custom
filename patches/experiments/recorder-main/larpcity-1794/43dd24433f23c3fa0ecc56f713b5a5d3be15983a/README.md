# LarpCity #1794 isolated screen

[Source](https://git.larpcity.xyz/larpcity/larp/commit/43dd24433f23c3fa0ecc56f713b5a5d3be15983a) applies directly with git apply after the dispatch probe on 01d42d5. Control tree 76ab3db4fe9170698269e60fe07fd8fecfe9c99d becomes 305f4f0bda0887cde0b2ce2c9a786484f61fc3ba. Legacy RT barriers use the upstream range bound by default. No bridge or shader source change. Use separate build-specific warm manifests.

Locked release RT and manifest tests passed 259, ignored 10 with temporary cache outside the repository. In bench_forward_builds, 32,768 forward checks at batch size 4,096 took 25.54 ms without bounds and 0.079 ms with bounds. This synthetic result does not establish frame savings.

Same 4K Performance route, FG off, 60 cap, presentation and dispatch sample enabled. First candidate run excluded for missing manifest. Score individual intervals from 3 through 140 seconds.

| Warm metric | Control | #1794 |
|---|---:|---:|
| Intervals | 7985 | 7992 |
| Over 35 / 40 / 50 ms | 7 / 3 / 2 | 13 / 4 / 1 |
| Excess over 35 ms | 53.91 | 63.71 |
| Worst ms | 53.74 | 59.49 |
| FPS / 1% / 0.1% | 58.29 / 35.18 / 24.19 | 58.35 / 32.43 / 23.51 |
| P95 / P99 ms | 20.19 / 24.68 | 20.16 / 25.91 |
| Entry ms, separate | 474.6 | 491.1 |

Seven slow frames from 116.922 to 118.199 s had only 0.260–0.454 ms in DXGI and 24.039–33.148 ms outside timed title calls. This capture cannot attribute the gap to RT. One pair fails screening and does not establish causality. Restored the control and left this archive out of replay.
