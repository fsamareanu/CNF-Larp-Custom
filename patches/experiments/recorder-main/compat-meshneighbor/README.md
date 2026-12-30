# Mesh neighbor screen

Independent residency experiment on [01d42d5](https://git.larpcity.xyz/larpcity/larp/commit/01d42d501e2310af5358f2f4069841a8da525b05).
The [related AMD proposal](https://git.larpcity.xyz/larpcity/larp/pulls/5242)
looks forward in catalog order and uses a background lane. This local
implementation looks one recipe back during startup. No code was
cherry-picked. The comments endpoint returned 404.

In a diagnostic warm capture three of five graphics blob names loaded
during the same late frame mapped to newly drawn recipes immediately
before a previously drawn recipe. The old pixel-sibling selector missed
all five. Probe only a preceding mesh/pixel pair, at most 576 per list.
Preserve the normal commit and card ceilings. The competing cost is
additional startup time and resident memory. No new switch. No raw
game material or capture is required to rebuild.

Apply integration.patch to RecorderMain for
420184f43d7c290adbf38fc6c32d7b794a55254d or on top of the timed,
material-sharded background collection build for
5ed90be37c0a8ef621c0acdba36d6ad4ce585e4a. The manifest fingerprints
make.rs. Warm separately and retain identical drawn history, driver
seed and instrumentation across arms. Do not promote on this screen alone.

Targeted tests from the source directory

    cargo test --locked -p larp-gpu --lib -- mesh_neighbor card_ceiling drawn_pipeline_residency commit_guard first_bind

## Rejected in the warm screen

Matched 4K Performance captures, 60 FPS cap, generation off, all recorder
groups, same input, driver seed and drawn history, separate valid manifests.
The startup-only pass is excluded. Count intervals from 3 through 140 seconds.

| Metric | Timed control | Mesh neighbor |
| --- | ---: | ---: |
| Resident graphics | 2593 | 3079 |
| Frames above 35 / 40 / 50 ms | 10 / 7 / 2 | 14 / 3 / 2 |
| FPS / 1% / 0.1% | 57.08 / 31.02 / 20.08 | 56.82 / 31.02 / 21.17 |
| P95 / P99 ms | 22.13 / 27.03 | 22.03 / 27.20 |
| Worst frame / title wait ms | 79.57 / 70.61 | 86.80 / 78.79 |
| Entry ms | 506.68 | 574.59 |

Five pipeline loads overlapped the control spike. None overlapped the
candidate spike, so those loads cannot account for the persistent delay.
The title waited for a worker waiting on a second worker. Between two bind
samples on that second worker 25.983 ms passed with only 633,743 thread
cycles. A second worker showed a 38.014 ms gap with 2,549,643 cycles.
Their next markers arrived 186 microseconds apart. The driver sample
preceded multiple completed calls. Investigate common blocking or off-CPU
time before attributing delay to dispatch. Restore the timed control.
