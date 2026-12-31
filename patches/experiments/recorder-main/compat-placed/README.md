# Common-chunk descriptor placement (rejected)

Research only. Based on [LarpCity draw.rs](https://git.larpcity.xyz/larpcity/larp/src/commit/01d42d501e2310af5358f2f4069841a8da525b05/crates/larp-gpu/src/draw.rs).
Apply integration.patch with git apply. The common-chunk check proves placement once before target selection and skips relocation and redundant validation when every entry is already together. Split lists retain the original bounded copy and final validation. No switches, shader translation or cache format changes.

Verified replay trees (input to output)

- RecorderMain dde2b45720b117c6543ae1ab24c3d0d073de3029 to 36e870c5ea8d33f49936a8ae08ba8b3532663d22
- Without feed timing dfce670be0f5d2ecd976e851cf0b6ffd0fe45523 to 25c5186a306ef10533695ecc92bea1c50c2569e8
- Matched instrumented control 76ab3db4fe9170698269e60fe07fd8fecfe9c99d to a1f5365ce4d782bbbbf5de8b3e355ef50ead2571

Locked release built. GPU draw tests passed (145 active, 32 ignored).
Excluded the manifest generation pass. Warm comparison, 3 to 140 seconds, 4K DLSS Performance, FG off, 60 cap, presentation and dispatch samples. Both loaded 6765 blobs with 4083 resident graphics pipelines.
Frames over 35/40/50 ms changed from 7/3/2 to 6/5/2. Excess over 35 ms rose from 53.907 to 75.366 ms. The 1% and 0.1% lows fell from 35.18/24.19 to 33.98/22.61 FPS. Near 121 seconds the dominant sampled worker median bind was 700 ns versus 600 ns and issue remained 200 ns. This single pair does not demonstrate a benefit. Restored the control without promotion or a reverse confirmation.
