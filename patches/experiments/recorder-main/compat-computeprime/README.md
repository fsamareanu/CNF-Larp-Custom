# First compute bind before publication (rejected)

Standalone experiment for [01d42d5](https://git.larpcity.xyz/larpcity/larp/commit/01d42d501e2310af5358f2f4069841a8da525b05).
Reuses the private unsubmitted command list idea in [graphics priming](../compat-primebind/README.md). Apply this patch alone. No matching prebind patch found in the local upstream review inventory. No new switch, PSO identity change, replacement or shader edit.

Three detailed captures had 15.05 to 19.36 ms summed slow first compute SetPipelineState work in second 15. Overlapping workers cannot be summed as frame delay. On native NVIDIA Windows, prebind each retained, unrequested compute pipeline while warming up. Leave normal first-use serialization intact. No submission or dispatch. Failures log once and leave publication unchanged.

Verified input and output with git apply --cached

- RecorderMain dde2b45720b117c6543ae1ab24c3d0d073de3029 to 2ff50e02c38a7a5832d63834fa11a314cee920e2
- Without feed timing dfce670be0f5d2ecd976e851cf0b6ffd0fe45523 to 9e7c6bd0b8a1c5dbf08a61a049ac879ccae97c2a
- Instrumented 76ab3db4fe9170698269e60fe07fd8fecfe9c99d to ab9e67b1f78fd433e3ef5322ee30f789255733ae

189 pipeline make tests passed, locked release built. 4K DLSS Performance, 60 cap, FG off, 3 to 140 s with presentation and dispatchsample. Both experimental runs primed 2681 pipelines with zero failures. Excluded first pass for manifest creation.

| Metric | Control | Warm candidate |
|---|---:|---:|
| Entry window max ms | 474.6 | 475.2 |
| Over 35/40/50 ms | 7/3/2 | 12/5/2 |
| Excess over 35 ms | 53.907 | 121.783 |
| FPS | 58.29 | 57.86 |
| 1% / 0.1% lows | 35.18/24.19 | 32.47/20.21 |
| P95 / P99 ms | 20.19/24.68 | 20.77/25.44 |
| In band % | 47.63 | 46.18 |
| Peak near 16 / 121 s ms | 51.440/53.737 | 96.995/55.399 |

Same seed, different learned manifests (4083 vs 3967 resident graphics). No causal inference. Frame 1831 had a 48.413 ms gap between timed calls before a 16.022 ms ExecuteCommandLists and 0.426 ms DXGI. The reduced capture cannot assign the gap to a specific wait. Dispatch sample gaps over 200 us near 121 seconds summed to 5.218 vs 3.822 ms on the busiest sampled worker. That interval includes unsampled work. Neither peak improved. Restore the control without promotion.
