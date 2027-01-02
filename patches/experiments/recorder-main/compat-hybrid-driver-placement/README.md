# Wider placement for D3D background compilation on large hybrids

Experimental change to [#1117](https://git.larpcity.xyz/larpcity/larp/pulls/1117).
Use the bridge alone on 3cc683e7b50043a35b94721d375c1344a76bab0e.
Replay produced a20287148328563ec83d99725f789a9199d4cc62.
LARP_BACKGROUND_QUIET=1 lets the driver use eight processors only when
all fast cores are bound to the title and at least sixteen single-threaded
cores in the slowest class are outside. Leave the switch unset normally.
No new worker, priority, unsafe, pipeline or shader changes. Four placement
tests passed. Both pilots placed all 16 driver threads on processors 24–31.
The upstream commit message was available but the comment endpoint returned
404. No full regression suite for this rejected probe.

During an earlier diagnostic a worker took 25.429 ms in ten repeated binds
above 1 ms and released the title semaphore 10 us before the wait ended.
Four of six samples landed in the NVIDIA user-mode driver. Other driver
threads were active. This does not prove contention. A separate diagnostic
delayed input to 65 s and saw 64 slow binds in seconds 7–14 versus 12
previously. The resident sets differed. Keep the ordinary input schedule.

Use the c3d6c10e97d8a4b8 manifest, presentation,psouse and standard cuts.
Exclude the initial seed miss. Controls are earlier unrestricted runs with
background work on, not the two-processor setting.

| Metric | Control 140 | Pilot 140 | Control 300 | Pilot 300 |
|---|---:|---:|---:|---:|
| Initial peak ms |594.6|595.7|662.5|684.9|
| Binds at least 1 ms from 3–14 s |93|47|82|81|
| Full frames >35/40/50 ms |7/2/1|4/2/1|5/1/1|4/2/1|
| Gameplay >35/40/50 ms |3/0/0|1/1/0|1/0/0|1/1/0|
| Gameplay FPS |58.86|58.85|56.92|55.91|
| 1% low |39.79|39.06|41.04|39.72|
| 0.1% low |29.81|30.24|33.10|31.71|
| 0.01% low |25.79|20.49|28.28|25.29|
| P95/P99 ms |19.47/22.65|19.45/22.52|21.20/22.76|21.95/23.50|
| Worst gameplay ms |38.771|48.809|35.908|44.202|
| In band % |47.28|46.75|44.17|44.19|

No recorded errors, lost events or obvious persistent visual corruption.
One dropped indirect warning in the short pilot. Both pilots had a worse
gameplay tail. The slow-bind reduction failed to repeat. Restore control.
