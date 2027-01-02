# Record the ray build earlier in unranked batches

[Upstream 7e44bf98](https://git.larpcity.xyz/larpcity/larp/commit/7e44bf98bb2e3853c3024b874d57bb85868f7aab)
credits SavageCore EngineHook. Archive source.patch SHA-256
09CB6FC2183891BC99F4826E2E539087F30DED3BD08464A348F9EC68DD0F3907.
Apply only compat-rt-first/integration.patch with git apply --index after
the inline span pair tree 3cc683e7b50043a35b94721d375c1344a76bab0e.
Bridge SHA-256 6DC071531DE8AFB17B5CF0BC9F973F38189A68D7F7438451B8B9D23BCE687F87.
Result 242a107fb7790ad427a9b7a68d3ed59e5f3d2e38. Same 139 added and removed
lines in order, with context adjusted for the older scheduler, manifest
and environment table. No paired lighting changes included.

Set LARP_REA_RT_FIRST=1 or 0 in isolated user.env with LARP_REA_SCHED=1.
Only a heavy whole phase 78 without render ranks can benefit. Preserve
readiness and page limits. The log confirms activation but does not
prove how often rank changed. Earlier diagnostics showed an RT worker
releasing a semaphore 17 us before a 10.199 ms wait ended near 122.25 s.
That observation cannot establish time saved by changing queue order.

Locked release, 62 scheduler tests, the manifest identity test and index
replay passed. No full suite or mutation tests for this screen. Initial
pilot created a new manifest and was excluded. Each scored run loaded
83,658 entries with the same binary, seed and presentation markers.
Use the documented four reset-relative exclusions from 3 to 140 s,
4K DLSS Performance M, 60 cap, FG off. Order off/on/on/off.

| Metric | Off A | On A | On B | Off B |
|---|---:|---:|---:|---:|
| Entry ms |608.3|642.0|573.4|609.3|
| Graphics primed |5992|5989|5992|5992|
| Inclusive >35/40/50 |5/3/1|5/3/1|8/4/1|3/2/1|
| Gameplay >35/40/50 |2/1/0|3/2/0|4/0/0|1/1/0|
| Gameplay FPS |58.62|58.68|58.78|58.77|
| Gameplay 1% |38.01|37.62|38.62|37.72|
| Gameplay 0.1% |29.54|27.90|29.82|30.71|
| Gameplay 0.01% |23.81|20.04|27.14|22.71|
| P95/P99 ms |19.80/23.43|19.72/23.38|19.61/23.03|19.41/23.65|
| Worst gameplay ms |41.992|49.892|36.842|44.032|
| In band % |47.49|45.51|47.28|47.29|

Keep separate from the baseline. The two slowest gameplay intervals
averaged 43.367 ms enabled and 43.012 ms disabled. On B improved the
worst frame, but both enabled runs had more frames above 35 ms.
No logged errors or failed binds. One indirect drop warning on Off B.
Sampled images showed no persistent corruption.
