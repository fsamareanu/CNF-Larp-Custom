# First colour-ramp read

[RecorderMain upstream](https://git.larpcity.xyz/larpcity/larp/commit/01d42d501e2310af5358f2f4069841a8da525b05)
already caches the formatted colour ramp. The first request after upload
can still block in Host::read_now. During a 50.94 ms frame the signalling
worker was sampled in the readback mutex during a 16.67 ms wait. The
sample does not establish the duration of mutex contention.

Adapt the [original placement snapshot](../../../prod/423d01e3e70af408f76a044e2a5898a4ed508862/compat-main/ramp-snapshot.patch)
to this tree. Retain tight bytes for eligible complete single-slice RGBA8
placements up to 1 MiB each, 32 MiB of reservations total. This costs a
CPU copy even for eligible textures never used as ramps. Drop the source
on promotion or successful formatted cache publication. Keep the upstream
object epoch check, stale fallback, unsent upload pins and ordinary readers.
No shader changes or configuration switch.

Replay integration.patch alone on RecorderMain for tree
c451349a7235a649c7166b22a4f67680f38f3cf9, or after bindtimed, material,
collect and quiettitle for c2545a7c77d841428f356036c262bfa88256f9f3.
Run from the source directory

    cargo test --locked -p larp-gpu --lib -- ramp loaded_ promotion

22 targeted tests passed. Treat this as an experiment pending matched runs.
