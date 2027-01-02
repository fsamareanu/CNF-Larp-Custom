# Two large texture read returns at capacity

Experimental only. Apply integration.patch to 3cc683e7b50043a35b94721d375c1344a76bab0e.
Replay produced f1c0decdbf403435d113ff7beb84820380b841ff.
[Upstream #1780](https://git.larpcity.xyz/larpcity/larp/pulls/1780)
already reuses a nearby fit. Its commit was available. The two review
endpoints returned 404 and 451. #6358 instead protects re-requested GPU
textures after eviction. There is no evidence of an eviction for these reads.

Two 2 MiB acquisitions accounted for 4.956 of 6.422 ms of reported acquisition
time in an earlier 813-read burst. At 117.883 s another worker issued 577
reads during a 16.642 ms wait. Acquisition totaled 5.039 ms rounded down
per event. The synchronous issue calls took 0.672 ms. Neither measurement
establishes the cost of zeroing alone.

Allow 1–2 MiB returns to displace a sub-page idle buffer when fewer than
two large buffers are idle. Bounded scans only on eligible full returns.
No new allocation, unsafe code, worker, switch or cache identity change.
The existing 16 slots, 32 MiB, pressure and clearing constraints remain.
Locked release and five focused tests passed. One manual benchmark ignored.
Full acceptance suites deferred for a rejected trial.

Same 83,679 entry seed, presentation and psouse. Prior 140 s control,
4 normal priority unpackers instead of 10, patch only, then both.
Keep all 12 workers. Score seconds 3–140. Exclude the four tracked cuts
from gameplay only. Single observations, no causal claim.

| Metric | Control | Four | Pool | Both |
|---|---:|---:|---:|---:|
| Entry ms |594.6|614.1|666.1|580.0|
| All >35/40/50 |7/2/1|6/3/3|5/2/1|7/3/1|
| Gameplay >35/40/50 |3/0/0|2/0/0|2/1/0|4/1/0|
| Gameplay FPS |58.86|58.59|58.71|58.53|
| 1% low |39.79|38.84|39.06|37.56|
| 0.1% low |29.81|29.50|28.73|27.31|
| 0.01% low |25.79|25.50|21.22|20.04|
| P95/P99 ms |19.47/22.65|19.98/22.80|19.77/22.77|20.02/23.29|
| Maximum ms |38.771|39.216|47.128|49.894|
| In band % |47.28|46.14|47.03|46.23|

Pool alone peaked at 31.766 ms during 12.5–13.2 s and 29.919 ms
during 117–119.8 s. At 8.212 s ExecuteCommandLists took 23.221 ms.
The combined peak at 12.099 s included 40.792 ms outside measured calls.
No errors, failed binds or obvious corruption in sampled images.
The two four-slot runs each logged one indirect execution drop warning.
Restore the control. No change to installed settings.
