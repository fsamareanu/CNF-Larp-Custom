# Grouped table scratch — rejected

Local follow-up to [2606](https://git.larpcity.xyz/larpcity/larp/pulls/2606) on [01d42d5](https://git.larpcity.xyz/larpcity/larp/commit/01d42d501e2310af5358f2f4069841a8da525b05). The review endpoint returned 404. Unlike [5402](https://git.larpcity.xyz/larpcity/larp/pulls/5402), no descriptor data crosses lists. Move six vectors as one lazy reusable box during a table bind. No switch or new unsafe code. This changes the warm manifest identity. Keep separate manifests.

Apply integration.patch to upload-lock control 9d4d225c8bd049fef694064c31696919bfb677de for tree 47c86187dd24f17fe3728478cf3f425233779239. Replay on plain RecorderMain yields fd309d585c29f47dd0bd4ac3df4e21071fd21d1c. Locked release built. Draw tests passed 145, ignored 32, including coverage of capacity reuse and accounting in the enabled set.

Exclude initial manifest creation. The presentation-only 3–140 s warm screen matched resident graphics (4083) and loaded blobs (6765), but the generated manifest contained six more entries. Versus control D, over 35/40/50 ms rose from 8/3/1 to 13/7/4. P99 rose from 24.65 to 24.95 ms. The peak near 121 s barely changed (53.74 to 52.97 ms).

Frame 8708 took 200.639 ms with 193.094 ms in ExecuteCommandLists and 0.275 ms in DXGI. The entire 270-frame log window reported three pipeline waits totaling 33.1 ms, longest 16.3 ms. This does not identify the inner blocker. Even removing that outlier leaves 12 frames over 35 ms and 96.025 ms excess versus 45.953 ms. Restore control. No claim of causality from this screen.
