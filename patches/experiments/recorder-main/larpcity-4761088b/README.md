# Paired lighting scheduler experiment

[Upstream 4761088b](https://git.larpcity.xyz/larpcity/larp/commit/4761088b53662fe2ff0d46df92f39bdf7f5fa8ee)
by gamingwithhomie. The original source.patch has SHA-256
1F0370D7542A1229813C84ACEB54D871442D1A40BD9F87228FFF1D17AE2C22A0.
After the inline span pair tree 3cc683e7b50043a35b94721d375c1344a76bab0e
apply only compat-paired-lighting/integration.patch with git apply --index.
SHA-256 4E7712FEEC8CA75DFDA7B595751BE243B6984995C4B7DE4B214938D20162A691.
Expected tree 830465fba0411952d3f28ae6a66d8b05e6628202.
Omit the is_lighting telemetry refactor because that helper is absent.
The scheduler and test hunks are unchanged. The initial batch may
prioritize the injected second lighting task after its producer when
no semaphore is required. Late picks still require readiness.
No new switches or shader or pipeline cache changes.

Locked release build and 62 subrender tests passed. Replay and reversal
matched both trees. Full suite and mutation testing were not run for this
screen. Keep outside the baseline. Short pilot 0.01% reached 28.10 FPS
with one gameplay interval above 35 ms. Both full comparisons reversed
the apparent gain. Order A pilot then control, B control then pilot.
Same warm 83,652 entries, 4K DLSS Performance M, 60 cap, FG off and
presentation recording. Use the reset-relative gameplay scoring in
docs/Performance.md. Include all intervals from 3 to 300 s for inclusive
counts. Each gameplay 0.01% low uses two intervals.

| Metric | Control A | Pilot A | Control B | Pilot B |
|---|---:|---:|---:|---:|
| Entry ms |672.2|641.3|573.6|625.1|
| Inclusive >35/40/50 |6/1/1|6/2/1|6/2/1|5/1/1|
| Gameplay >35/40/50 |2/0/0|3/1/0|1/1/0|4/0/0|
| Gameplay FPS |56.74|56.81|56.89|56.56|
| Gameplay 1% |39.81|40.22|39.70|39.31|
| Gameplay 0.1% |31.61|31.71|31.59|30.37|
| Gameplay 0.01% |27.31|23.86|26.52|25.86|
| P95/P99 ms |21.48/23.03|21.47/23.00|21.43/23.13|21.58/23.20|
| Worst gameplay ms |37.290|44.976|40.698|39.954|
| In band % |43.49|43.77|43.96|43.95|
| Worst 195–251 s ms |28.102|27.657|27.620|28.827|

No logged errors. Both pilots warned once about dropped indirect execution.
One white screenshot in pilot B at about 132 seconds cannot establish
visual correctness at that instant. Later samples showed the normal route.
No frames above 35 ms in the boat window in any arm. Prioritize the
4.5 and 116–122 s gameplay gaps for future work.
