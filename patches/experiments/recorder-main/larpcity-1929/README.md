# Lighting gate experiment

Inactive. Keep bounded wake pacing. Do not replay the archive patches as
well as the integration. Apply compat-recorder-main/integration.patch
once to tree efd307f0a0abc3c82cbbba3a6ebcab5b978ae270 to reproduce
31479119a35a15a6ea7260bfe779b7a66ff56048. The bridge adapts the pass
and safe-mode guard to the earlier translator and preserves switch
fingerprinting. Sources are first-parent diffs from LarpCity
[11f3522](https://git.larpcity.xyz/larpcity/larp/commit/11f3522b43b48490626195afe8e1abe5dc0f1530)
and [6c7ef23](https://git.larpcity.xyz/larpcity/larp/commit/6c7ef2361bf251e01d35a720b755fdccb305c391).

Enable LARP_LIGHTING_GATES=1 and LARP_WAVE_FAST_SKIP=1 together only
for this experiment. Use separate shader caches and a seeded manifest
per executable. Ten compiler tests and the safe-mode test passed.
Offline translation changed 14 of 241 sampled programs with both switches.
All 241 outputs validated. Gates alone changed none of this sample.

4K DLSS Performance M, FG off, 60 FPS cap. Order left to right. Warm
manifest counts 83653 pilot and 83675 control. Same 1588 drawn keys.
Score 3–300 seconds with the documented wake comparison cut windows.
First control used shifted view markers after a longer world entry.
Keep the two additional reset-adjacent frames at 151.7 seconds in score.

|Metric|Pilot A|Control A|Control B|Pilot B|
|---|---:|---:|---:|---:|
|Entry ms|678.2|1217.6|687.7|690.8|
|Raw >35/40/50 ms|5/3/2|11/8/5|6/3/1|7/4/3|
|Gameplay >35/40/50 ms|2/1/1|8/6/4|3/1/0|4/2/2|
|FPS|55.53|56.39|56.48|56.30|
|54–60 FPS %|66.08|70.98|70.46|70.17|
|1% low|37.98|35.63|40.92|38.87|
|0.1% low|29.23|16.83|32.08|28.77|
|0.01% low|19.50|5.32|24.70|19.43|
|P95/P99 ms|21.80/23.76|21.22/22.93|21.22/22.62|21.41/23.32|
|Worst gameplay ms|64.738|197.244|42.976|51.619|

Control A alone had three frames over 100 ms. The reversed pair lost
on all three lows. No repeatable gain. No failed binds or logged errors.
A dropped indirect warning occurred in pilot A. No obvious persistent
corruption in sampled screenshots.

## Diagnostic follow-up on restored control

At 147–157 s, 535 intervals, worst 27.91 ms, no frames over 35 ms.
At 9–16 s, 393 intervals, 49.743 ms at 12.813 s and 59.362 ms at the
15.764 s reset (return at 15.790 s). Zero lost events in both captures.
These windows used extra probes and are excluded from scores.

In the 49.743 ms frame, title waits totaled 36.312 ms. The 14.286 and
15.952 ms waits on the same semaphore had different signaling threads.
During the latter, 278 ordinary ExecuteIndirect records on the final
sender totaled 12.8357 ms between 3791688 and 3807628 us. The matching
signal preceded wake by 12 us. The matching PDB located the sender
in State::execute_indirect. Each ordinary call over 200 us used a PSO
pointer seen on that worker at least 103 times earlier in the capture.
No psowait or psomake event on that frame. These timings include
descheduling. They do not prove driver execution or shader compilation.
