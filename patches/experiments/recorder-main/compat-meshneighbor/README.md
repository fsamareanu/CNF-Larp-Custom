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
