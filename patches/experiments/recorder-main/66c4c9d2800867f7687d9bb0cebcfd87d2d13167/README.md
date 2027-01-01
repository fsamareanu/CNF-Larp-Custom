# Material projection screen

[Upstream merge](https://git.larpcity.xyz/larpcity/larp/commit/66c4c9d2800867f7687d9bb0cebcfd87d2d13167)
includes d90700eb and the live-pick fix 4110304e. Review API returned
403. source.patch is the full binary-capable Git diff against parent one.
Apply only compat-01d42d5/integration.patch to the instrumented benchmark
tree c5d291f8c3d271cd9a138fefc3e56ba25d4b5230. Expect
60bbe485ad3a71699a33c4b67bc54b486d4aa486. Keep word_slot in the plan,
adapt the option table and register the runtime setting for cache isolation.
No shader changes. The setting only projects constant writes on eligible
fast binds. All other changes still use normal invalidation.

In the private fixture user.env compare LARP_MATERIAL_CONSTANTS=0 and
1 with fast bind enabled by default. Same release, 83,653-entry manifest,
4K DLSS Performance, FG off, 60 cap, benchmark profile plus bindphases
and psouse. Order off A, on A, on B, off B. Seconds 3–140. Gameplay
excludes [120.85,121.05) only.

| Metric | Off A | On A | On B | Off B |
|---|---:|---:|---:|---:|
| Entry ms | 581.3 | 499.8 | 523.4 | 524.6 |
| All >35/40/50 ms | 9/4/0 | 9/4/2 | 9/4/0 | 10/3/2 |
| Gameplay >35/40/50 ms | 7/3/0 | 8/3/1 | 7/2/0 | 8/2/2 |
| Gameplay FPS | 57.60 | 57.99 | 57.70 | 57.92 |
| 1% / 0.1% lows | 34.49/24.98 | 34.53/23.82 | 33.91/25.69 | 34.35/24.10 |
| P95/P99 ms | 21.26/25.11 | 20.67/24.45 | 21.17/25.76 | 20.62/25.05 |
| Worst gameplay ms | 47.811 | 58.471 | 48.657 | 53.576 |
| 54–60 FPS share | 44.78% | 46.53% | 46.13% | 46.54% |
| 227-list interval ms | 46.053 | 58.471 | 48.657 | 53.576 |
| Logged slow binds | 18012 | 17209 | 17347 | 17432 |

Both settings totaled 15 gameplay frames above 35 ms and five above
40 ms. The percentile direction reversed. Keep experimental. No dropped
recorder events, logged errors or obvious screenshot corruption. On A
logged one indirect mesh warning also seen in unpatched builds. The warning
is once per signature, so it does not count dropped draws. Targeted
material, user data, fast bind, manifest and pipeline source tests passed.
