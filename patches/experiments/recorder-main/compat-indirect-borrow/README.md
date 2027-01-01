# Borrow indirect resources during command recording

Private experiment on [LarpCity](https://git.larpcity.xyz/larpcity/larp/src/commit/01d42d501e2310af5358f2f4069841a8da525b05/crates/larp-gpu/src/draw.rs). The local PR inventory had no equivalent. Motivation and measured worker chain are in docs/Performance.md. Apply integration.patch with git apply --index to RecorderMain c5d291f8c3d271cd9a138fefc3e56ba25d4b5230. Replayed tree 47264e6b03536ba57898eeac441baf66ee599643.

Use the argument resource already held through command recording or borrow the owned scratch record. The second reference is unnecessary except for diagnostics. Cache references to the common 12-byte dispatch and mesh command signatures with two process-wide slots. Fall back for other strides and mock signatures. Keep failed creations retryable. No change to the clamp, list order, split counts, image settings, shaders, runtime switches or existing device lifetime. No additional unsafe blocks. Changing draw.rs required a fresh manifest. The seed run had an unexplained 184.419 ms frame at 118.123 s. Its manifest was missing so it was excluded from scoring.

Focused tests passed 107 with 8 ignored before restoring the unused-variable attribute to its original binding. Final replay and locked release build passed. Full workspace, diagnostics feature and device suites were not run for this experiment. Presentation group, warm manifests with 83,655 entries, driver background work and buffer memo off. 4K DLSS Performance, cap 60 and FG off. Score 3–140 or 3–300 s, excluding [120.85,121.05) and [277.45,277.85) only from gameplay. A ran pilot first, B control first.

| Run | Entry ms | All >35/40/50 | Gameplay >35/40/50 | FPS | 1%/0.1%/0.01% | P95/99 ms | Worst ms | Band % |
|---|---|---|---|---|---|---|---|---|
| Pilot A |462.7|4/2/0|3/1/0|58.31|36.29/27.50/20.38|20.21/23.86|49.068|49.15|
| Control A |493.5|7/2/2|6/1/1|58.18|35.98/26.14/19.92|20.55/24.29|50.198|47.32|
| Control B |507.1|7/1/0|5/0/0|58.13|35.17/27.82/25.69|20.51/25.22|38.933|47.98|
| Pilot B |479.1|5/3/1|3/1/0|58.25|35.24/27.70/20.64|20.14/24.73|48.452|49.61|
| Control 300 |517.1|6/2/1|5/1/0|56.30|37.02/29.52/24.09|21.85/24.39|45.216|42.95|
| Pilot 300 |496.3|7/4/1|5/2/1|56.13|38.02/28.80/19.91|22.03/23.77|50.546|43.69|

Short pooled lows from the slowest ceil(N * fraction) frames were 35.51/26.95/22.40 to 35.70/27.59/20.51. Count over 35 fell 11 to 6, including the two pilot intervals immediately outside the cut. The same-session full control was reused from the buffer memo comparison. Both full runs logged the indirect drop warning, no errors, no obvious persistent corruption on sampled images. Pilot frames at 122.512 and 125.432 took 50.546 and 49.917 ms vs control 37.137 and 45.216. Keep experimental because the extreme low worsened on both pooled short and full comparisons. Private baseline restored.
