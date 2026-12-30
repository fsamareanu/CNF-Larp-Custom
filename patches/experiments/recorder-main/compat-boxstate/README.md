# Draw-state ownership experiment (rejected)

Local change on [01d42d5](https://git.larpcity.xyz/larpcity/larp/commit/01d42d501e2310af5358f2f4069841a8da525b05).
Related work on [pool budgeting](https://git.larpcity.xyz/larpcity/larp/pulls/1227)
and [retirement queues](https://git.larpcity.xyz/larpcity/larp/pulls/4119)
addresses different costs. No imported changes. Preserve the pool limits
and retirement lifetime. Move a Box between the recording, detached list,
merged guest and pool. This adds indirection and an allocation on a miss.
No new unsafe block, settings, shader or cache identity changes.

A preceding diagnostic captured 36 title samples at one memcpy caller
moving a 9,472-byte release record. The changed test layout measured
3,648 bytes for Detached and 5,856 for the separate draw state.
Apply integration.patch to RecorderMain ea358b217efc2bccdfdb56046d177e74e6f5b72f
for fa6d9c554706da12f764efea488666fbf6d5478f or to the combined
control 327e56356abc0133752e9b784bc5f9a6a818d4e0 for
1ef044587d7d72fb96de337e0d5e93743c15d28c.

    cargo test --locked -p larp-gpu --lib -- spare_state recording_state_rejects closed_recording detach recycle_identity take_in_order list_order list::thin::merge::tests --nocapture

41 passed. One adapter-dependent isolated submission test ignored by the
suite. Warm manifest loaded, 4K DLSS Performance, FG and debug off,
60 cap, 3–140 s, same original history and earlier combined control.

| Variant | >35/40/50 ms | FPS | 1% / 0.1% | P95 / P99 ms | Worst ms | Entry ms |
|---|---|---|---|---|---|---|
| Combined | 13/3/1 | 56.57 | 31.56/22.36 | 22.55/27.18 | 78.35 | 513.58 |
| Boxed | 16/7/1 | 57.13 | 31.12/21.23 | 22.09/27.01 | 68.27 | 538.62 |

Title ExecuteCommandLists calls at least 2 ms rose from 788 to 2,458.
P95 summed per frame by call completion rose from 6.108 to 8.476 ms.
Of 470 samples within those long calls, 68 mapped to two Touch::of
locations, up from 29 of 236. Single screen, no causal claim. Restore
the control and keep this experiment outside the selected stack.
