# Lighting-only translation, counterbalanced screen

[Original commit](https://git.larpcity.xyz/larpcity/larp/commit/17d8980aa4a460b0b9b0787a3684439f303e3988)
inspired by [Mandy](https://github.com/MandyFR/mandy/commit/16477f2617b4ad2a7b87191c44f3ce132dd454e6).
The full-index export applies directly to c5d291f8c3d271cd9a138fefc3e56ba25d4b5230
and replays to 64562d3ce10932a462efc542b0061322f1f12bdd. Review API returned 403.
The later upstream merge excludes lighting from title-list merging. This
older base already requires Workers mode for that feature. The new worker
observation hook checks the build and call site and reads a live task
before the original call. No new split or reorder. No cache invalidation.

Use the private benchmark profile plus bindphases,psouse. Only vary
LARP_DEFER_LISTS between 0 and lighting. Leave LARP_REA_SCHED unset.
Same locked binary, independent seed resets, 83,657 manifest entries
and 83,652 completed pipelines throughout. Subrender 61, Safe Mode 83,
thin lists 125 (four ignored), pipeline sources 3 passed. Deferred the
full suite for this rejected experiment. Zero errors and recorder losses.
One dropped indirect warning in each of the first three runs, none in
the fourth. No obvious persistent corruption on sampled screenshots.

| 3–140 seconds | Direct A | Lighting A | Lighting B | Direct B |
|---|---:|---:|---:|---:|
| Entry ms | 492.7 | 516.1 | 500.2 | 513.8 |
| Over 35/40/50 ms inclusive | 7/5/2 | 9/5/2 | 14/10/2 | 8/4/2 |
| Excluding [120.85,121.05) | 6/4/1 | 7/3/1 | 13/9/1 | 6/2/1 |
| FPS | 57.61 | 57.80 | 57.62 | 57.53 |
| 1% / 0.1% low | 34.29/23.53 | 34.20/24.91 | 32.38/21.46 | 33.88/24.01 |
| P95/P99 ms | 21.11/24.88 | 20.86/24.65 | 21.49/25.67 | 21.16/25.39 |
| 54–60 FPS share | 45.12% | 46.67% | 45.85% | 45.32% |
| Worst gameplay ms | 70.179 | 52.111 | 53.924 | 64.994 |
| 227-list burst ms | 70.179 | 34.975 | 53.924 | 64.994 |
| Excess above 35 ms | 63.404 | 41.207 | 110.675 | 53.802 |

Adaptive translation chose a worker period in A. B selected the title for
both long periods. The individual chunk decision was not logged. The burst
shortened twice but admission peaks were not consistently lower. In B the
last logged minute had zero submission waits for translation despite
recurrent stalls. Gameplay >35 rose from 12 to 20, >40 from 6 to 12.
Keep direct translation. Control source and fixture restored.
