# Rejected screen — transient table reuse

Applied to [01d42d5](https://git.larpcity.xyz/larpcity/larp/commit/01d42d501e2310af5358f2f4069841a8da525b05)
with RecorderMain. No new switch. Skip borrowing the table on an idle
transient bind under LARP_OPT_DRAW_BIND, with the same generation, owner,
write, stage and selected-entry checks as the upstream whole-bind path.
Keep persistent tables unchanged. No cherry-pick. Related reviews
[424](https://git.larpcity.xyz/larpcity/larp/pulls/424),
[1657](https://git.larpcity.xyz/larpcity/larp/pulls/1657) and
[5402](https://git.larpcity.xyz/larpcity/larp/pulls/5402) cover broader
bind reuse or persistent tables. The comments APIs returned 404.

While the signaling worker in the second ramp run was processing commands,
137 of 168 sampled compute binds in the 18.596 ms handoff had table work
as their longest phase. This does not assign the entire delay to tables.
During the surrounding 204-frame window the control path built 16,448
transient and 123 persistent tables per frame on average.

Replay alone after RecorderMain for 1bed2549e3d8e3c8f076270f5a6eb4a7dc77eaf8
or after bindtimed, material, collect and quiettitle for
c0d3f5a5b0012ebd0d3585890a19e9f39982dae7. The draw.rs change needs its
own warm manifest. Exclude the 8-second priming pass. Release built.
54 targeted tests passed plus the two ignored hardware checks run separately.
The barrier check requires LARP_D3D12_DEBUG=1 in its test process only.

    cargo test --locked -p larp-gpu --lib -- fast_bind tablefill draw_bind owed standing transient_

Matched warm screen, 3–140 s, 4K DLSS Performance, FG and debug off

| Arm | Entry ms | FPS | 1%/0.1% | P95/P99 ms | >35/40/50 ms | Worst ms |
|---|---:|---:|---:|---:|---:|---:|
| quiettitleB | 503.93 | 56.64 | 30.61/19.56 | 22.42/27.07 | 13/10/5 | 63.57 |
| slotidleA | 522.28 | 56.32 | 28.98/17.48 | 22.71/28.29 | 20/10/5 | 72.94 |

Rejected, control restored. The 121 s spike persisted. Two additional
frames at 119.682 and 120.203 s sampled the sender in make::wait_for.
Overlapping pipeline jobs took 15.711 and 14.985 ms, including 9.375
and 9.625 ms in driver creation from blobs. Both mapped to mesh recipes
absent from seed draw history and present after play. No direct wait-to-key
link was recorded. The variation cannot be attributed solely to this patch.
