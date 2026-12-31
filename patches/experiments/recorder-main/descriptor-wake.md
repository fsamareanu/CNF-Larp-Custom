# Descriptor reader wake screen

Use the [RecorderMain](README.md) feedlock control (tree
9d4d225c8bd049fef694064c31696919bfb677de). A sampled compute worker
was in descriptor::read_record during the 121 s burst. The sample
does not establish that it slept. Screen the existing upstream
[LARP_DESCRIPTOR_RECORD_WAKE](https://git.larpcity.xyz/larpcity/larp/src/commit/01d42d501e2310af5358f2f4069841a8da525b05/crates/larp-gpu/src/descriptor.rs)
option. It changes both stripe mapping and wake behavior.

Run with 1 in the fixture user.env, then unset. Same executable, warm
seed, presentation-only timing, 4K DLSS Performance M, SDR, FG and
debug off, 60 cap. Count base intervals from 3 to 140 s.

| Metric | Earlier default D | Wake A | Fresh default E |
|---|---:|---:|---:|
| >35 / 40 / 50 ms | 8/3/1 | 11/6/2 | 8/3/2 |
| Excess above 35 ms | 45.953 | 82.507 | 45.547 |
| FPS | 58.42 | 57.82 | 58.07 |
| 1% / 0.1% low | 34.79/24.96 | 33.07/22.20 | 34.40/24.57 |
| P95 / P99 ms | 20.21/24.65 | 20.79/25.22 | 20.61/24.70 |
| Worst ms | 53.74 | 54.86 | 51.20 |
| Entry window maximum ms | 501.6 | 462.5 | 547.9 |
| Resident graphics | 4083 | 4070 | 4083 |

Reject for promotion. The 120.8–121.2 s excess fell from 21.686 to
12.591 ms vs E, but across 116–123 s it grew from 26.535 to 54.175 ms
with six slow frames in both. Both loaded the 83,652-entry manifest
and reported zero shader misses and no new pipelines without blobs
during startup. Different residency prevents isolating a causal effect.
Keep default and compare the whole cluster in future screens.
