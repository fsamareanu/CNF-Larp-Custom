# Refresh the bounded streamed texture read pool

Local experiment after [upstream #1780](https://git.larpcity.xyz/larpcity/larp/pulls/1780)
on inline binding tree 3cc683e7b50043a35b94721d375c1344a76bab0e.
Apply integration.patch alone to obtain 50cb8382c6ae85f98224d08901393703fa8ea471.
No new switches, unsafe operations, shader or pipeline identity changes.
Keep the full-pool byte ceiling by accounting for the remaining 15 slots
before accepting a replacement. Retire the displaced box outside the lock.
This adds a bounded scan and rotation on returns to a full pool. A miss on
the nonblocking lock and the existing pressure flush are unchanged.

Local size replay used 6,222 requests with assumed return delays. At 16
outstanding requests the old and new pools reused 1,407 and 4,367 buffers.
This models the sequence and excludes contention. Return times were not
recorded. At 256 outstanding requests large hits were 78 and 77.
A standalone check failed on the original code. Five locked release tests
passed (pool and manifest), with the manual burst benchmark ignored.
Verified replay and release build, no full regression suite for this probe.

| Metric | Earlier control 140 | Pilot 140 | Pilot 300 A | Fresh control 300 | Pilot 300 B |
|---|---:|---:|---:|---:|---:|
| Initial peak ms |594.6|606.8|636.5|664.8|595.2|
| Full >35/40/50 ms |7/2/1|3/2/1|5/2/1|5/1/1|5/1/1|
| Full 0.01% low FPS |16.02|14.35|17.64|20.56|20.37|
| Gameplay >35/40/50 ms |3/0/0|0/0/0|1/1/0|1/0/0|2/0/0|
| FPS |58.86|58.83|56.99|56.92|57.07|
| 1% low |39.79|39.97|40.05|41.04|40.60|
| 0.1% low |29.81|31.83|31.53|33.10|32.18|
| 0.01% low |25.79|29.40|24.46|28.28|27.25|
| P95/P99 ms |19.47/22.65|19.65/22.36|21.30/22.83|21.20/22.76|21.20/22.73|
| Peak ms |38.771|34.011|47.612|35.908|38.010|
| In band % |47.28|47.14|43.59|44.17|43.59|

Use the same warm manifest c3d6c10e97d8a4b8 and presentation,psouse.
Score gameplay with the confirmed cuts from docs/Performance.md.
Both long pilots lost all three lows against the intervening control.
Pilot A had one dropped indirect execution warning. No logged errors or
visible persistent corruption in the sampled frames. A separate detailed
capture in seconds 12–14 measured 18.259 ms summed acquisition across 3,332
reads versus 16.512 ms across 3,301 control reads. No direct hit counts.
There were pre-DLSS queue wait warnings. Keep this outside the baseline.
