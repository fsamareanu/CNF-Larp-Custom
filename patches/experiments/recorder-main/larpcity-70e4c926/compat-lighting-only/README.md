# Lighting split with an intact water phase

Private experiment only. Apply ../source.patch from [LarpCity 70e4c926](https://git.larpcity.xyz/larpcity/larp/commit/70e4c9267450d4bd0a197cb9ca9a84f4b1ceabd5) to RecorderMain c5d291f8c3d271cd9a138fefc3e56ba25d4b5230, then git apply --index integration.patch on 497c353310dd044c669a39cbacf635291e6849e8. Verified output 75d9d663604f48dc23088cbdca6ce8630d46cac5. No added unsafe block, one phase-ID filter at split planning, no new switch or shader identity change. Existing LARP_REA_SCHED=1 only. Keep off outside experiments.

Two reversed warm 4K DLSS Performance pairs with FG off, cap 60, background driver work disabled and presentation recording only. Off and On used the same corrected mirror executable. On splits lighting and water. Light uses the separate patch and splits lighting only. All loaded 83655 manifest entries. No logged errors. The first four runs each warned once about dropped indirect execution. Sampled screenshots showed no persistent defect. Score 3 to 140 seconds, excluding [120.85,121.05) except All.

|Run|Entry ms|All >35/40/50|Gameplay >35/40/50|FPS|1/0.1/0.01% lows|P95/99 ms|Worst ms|Band %|
|---|---|---|---|---|---|---|---|---|
|On A|503.8|9/6/1|7/5/0|58.75|37.65/24.77/21.73|19.48/22.49|46.028|50.19|
|Off A|477.3|6/4/3|5/3/2|58.13|34.10/23.85/16.75|20.50/25.17|59.688|49.52|
|Off B|471.0|5/2/0|4/1/0|58.15|35.29/27.70/23.43|20.57/24.62|42.684|47.86|
|On B|536.9|8/6/1|7/5/0|58.79|36.53/24.52/20.23|19.41/22.92|49.429|49.17|
|Light|553.1|13/5/2|11/3/1|58.72|36.44/23.56/17.47|19.58/22.70|57.251|49.36|

Across each pair of same-mode runs take 1000 divided by the mean of the slowest ceil(N * fraction) intervals. Off to On pooled 0.01% rose 17.62 to 20.33 (both slowest controls in Off A), 1% rose 34.67 to 37.04, 0.1% fell 25.59 to 24.31. Both orders had more >40 ms intervals enabled. Retain as experiment. Light still showed 38.217 ms at 122.318 and 49.451 ms at 125.316. Splitting water is not required to reproduce these spikes. Screen stopped after one Light run. 61 focused subrender tests passed including ring wrap, locked release built. No full suite or live deployment. Baseline source and fixture executables restored.
