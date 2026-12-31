# Automatic near-cap pacing without frame generation (rejected)

Standalone test on [01d42d5](https://git.larpcity.xyz/larpcity/larp/commit/01d42d501e2310af5358f2f4069841a8da525b05). Use git apply on integration.patch. The existing [flip wait](https://git.larpcity.xyz/larpcity/larp/commit/fd7aa347b) and [qfv rate rule](https://git.larpcity.xyz/larpcity/larp/commit/918fca6007e6900fd152d8e9045f880b134d701a) already distinguish catch-up ticks from evenly spaced waits. Review numbers on the current host referred to unrelated issues. Based on the upstream commit descriptions and implementation.

Only on the patched arm, LARP_EVEN_PACING=auto in isolated user.env uses the existing near-cap decision without requiring generated frames. No change to the cap, tick accounting, default mode or existing on/off overrides. No shader or pipeline changes. Remove the opt-in with the experimental patch.

Replay input and output trees

- RecorderMain dde2b45720b117c6543ae1ab24c3d0d073de3029 to 1f6e2464be02bea914ca190fd36cf1da79eda831
- Without feed timing dfce670be0f5d2ecd976e851cf0b6ffd0fe45523 to ffcf459c67c424d5c515e9caac0fe46552fcfbc5
- Instrumented 76ab3db4fe9170698269e60fe07fd8fecfe9c99d to f27c03af342f6bc71470349a4b000a4fa98cf1c3

Locked release built. 32 frame and pacing tests passed, one ignored. Log confirmed selected policies. 3–140 s warm, 4K DLSS Performance, 60 cap, FG off, presentation and dispatchsample. Each loaded 83659 manifest entries, 4083 resident graphics and 6765 blobs. No logged errors or obvious corruption in periodic screenshots.

| Metric | Default | Forced (1) | Auto |
|---|---:|---:|---:|
| Entry window maximum ms | 474.6 | 544.9 | 550.4 |
| Over 35/40/50 ms | 7/3/2 | 15/4/2 | 10/3/3 |
| Excess over 35 ms | 53.907 | 105.067 | 77.910 |
| Worst ms | 53.737 | 74.219 | 59.513 |
| FPS | 58.29 | 58.18 | 57.76 |
| 1% / 0.1% lows | 35.18/24.19 | 32.66/21.39 | 32.16/22.42 |
| P95 / P99 ms | 20.19/24.68 | 20.20/25.14 | 20.69/26.22 |
| In band % | 47.63 | 49.81 | 49.77 |
| Below 16 ms | 559 | 79 | 130 |
| P95 absolute adjacent change before / after 90 s, ms | 2.845/4.179 | 1.069/3.766 | 2.037/4.015 |

Fewer short intervals and smaller typical changes did not translate into fewer slow frames. The forced 74.219 ms interval included 63.554 ms in one ExecuteCommandLists. The auto peak had a 31.782 ms gap between calls. These screens do not establish the cause of the individual peaks. No promotion. Control restored.
