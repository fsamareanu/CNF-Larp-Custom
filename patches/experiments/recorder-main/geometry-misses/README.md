# Remember failed geometry searches

[Source](https://git.larpcity.xyz/larpcity/larp/commit/577c52a9f3ed8b3eb2f6bee88574a41a6f7bd88c)
archived by git format-patch -1 --full-index --binary. No adaptation.
Commit comments endpoint returned 403. Apply source.patch to
3cc683e7b50043a35b94721d375c1344a76bab0e to get
d58746bbefd964a3d9b14db559a19634a1684e6d. Leave out of the baseline.
The geometry drain stage had previously taken 2.86–6.58 ms near 11.8 s.
The stage includes lock acquisition and retirement. It does not identify
a failed search. The patch skips repeated failures under that same lock
until returning a range could change the answer. No unsafe changes.

Release build, replay and 41 checks passed. Five ignored, then ran
geometry_miss_cost separately. Median time for 4096 repeated misses
in 4096 holes fell from 39.1081 ms to 23 microseconds. No full acceptance
suite for a rejected screen. New build required a new manifest. Discard
its seed run. Use the same 83,655 entries with LARP_GEOMETRY_MISSES=0
then 1 in the private fixture. The switch is runtime only.

| 3–140 seconds, four cuts scored separately | Off | On |
|---|---:|---:|
| Entry ms |660.3|596.2|
| Inclusive >35/40/50 |1/1/1|13/5/3|
| Gameplay >35/40/50 |0/0/0|8/2/1|
| FPS |58.63|58.77|
| 1% / 0.1% / 0.01% |38.82 / 30.87 / 28.59|37.61 / 25.57 / 17.65|
| P95 / P99 ms |19.98 / 23.03|19.65 / 22.75|
| Worst gameplay ms |34.981|56.651|
| In band % |46.67|46.69|

One pair gives no reliable causal estimate. Slow binds of at least 1 ms
over the inclusive window fell from 264 to 229. Of those, 17 then 15
started while the same pipeline wrapper was busy. Four of the eight
gameplay spikes occurred near 13 seconds, with just three slow binds
in 12.90–13.26 s versus seventeen in control. No increase in bind
overlap explains the regression. No errors, failed binds or apparent
persistent screenshot corruption. One indirect drop warning in control.
