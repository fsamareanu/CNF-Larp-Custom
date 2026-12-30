# Rejected screen: residency immediately before historical mesh pairs

[Base](https://git.larpcity.xyz/larpcity/larp/commit/01d42d501e2310af5358f2f4069841a8da525b05).
Local follow-up to [mesh pairs](../compat-meshpairs/README.md) and the earlier
[neighbor experiment](../compat-meshneighbor/README.md). No upstream code
copied. Only predict a preceding mesh material when the pair begins with
a historical draw. Stay within the current unpublished batch and require
exclusive access. At most 96 extra predictions under existing commit and
card guards. No runtime settings. Prime a matching manifest before scoring.

Apply integration.patch after mesh pairs on 8e92898159474f734c5a4d1190ba03c1dfdf2a4a
for 115a5b775f27a6920bbd68b7eafb67184c9e60f5 or after the combined
control 327e56356abc0133752e9b784bc5f9a6a818d4e0 for
ab9cb127913603f504705189a34a040cfbd9df76. 34 targeted tests passed.

    cargo test --locked -p larp-gpu --lib -- mesh_pair_lead first_bind mesh_pair_residency card_ceiling drawn_pipeline_residency commit_guard ramp loaded_ promotion

Fixed 4K DLSS Performance, FG and debug off, 60 cap, seconds 3–140.
The earlier control used the same warm history and instrumentation.

| Variant | >35/40/50 ms | FPS | 1% / 0.1% | P95 / P99 ms | Worst ms | Entry ms |
|---|---|---|---|---|---|---|
| Combined | 13/3/1 | 56.57 | 31.56/22.36 | 22.55/27.18 | 78.35 | 513.58 |
| Pair lead | 21/8/3 | 56.38 | 28.20/14.54 | 22.49/27.76 | 232.93 | 563.02 |

37 extra hints. Both targeted pipeline creations disappeared. The peak
near 121 s fell to 45.81 ms. Over 35 ms after 90 s rose from 10 to 17.
Reject for the overall screen. A separate frame at 28.743 s included
211.939 ms inside ExecuteCommandLists. 36 title samples shared the
memcpy caller in list::detach while pushing a 9,472-byte Detached value.
Memory load was 98%. Repeated calls have the same return address. This
cannot distinguish a single faulting copy from repeated calls, nor
establish the effect of residency on this frame.
