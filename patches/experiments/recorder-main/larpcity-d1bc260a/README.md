# Phase 58 compute dispatch experiment

[Source by gamingwithhomie](https://git.larpcity.xyz/larpcity/larp/commit/d1bc260aa9d7bc2133f584d64d6715da76462f2e)
from parent 989b834956470a50ac24864e9414e63c8f294b34. Archive only
source.patch (SHA-256 08DBC4C1FADC1F37316902A965AEE7F2662155746EB97A3702E647945BBFDCB3).
Apply only [the complete bridge](compat-01d42d5/integration.patch) with
git apply --index on RecorderMain job timing tree
c5d291f8c3d271cd9a138fefc3e56ba25d4b5230 to obtain
37d02b915fc2eb1c081316e7e3cf0f0e89c7a506. No shader changes.
The Safe Mode and documentation hunks use this base's context.
This revision has no early pool eviction or HostList.tracks_pool.
State::bind starts serial tracking under hold_freed alone. The bridge
requires a live serial under exactly that condition. Never transplant this
guard to a base with early eviction. Preserve the upstream guard there.

In an isolated user.env use the recorder-main-benchmark.env profile,
append bindphases,psouse to the capture groups and compare
LARP_NATIVE_PHASE_58=0 against 1. Requires immediate DIRECT recording,
phase hooks and LARP_FAST_BIND_DIRTY. Safe Mode disables it. Ordinary
dispatch handles refusals before any emission. The switch is runtime only.
The executable needed its own manifest. Discard the seeding run.

Locked release built. The native phase test, 11 fast bind, 9 overlap
and 84 Safe Mode tests passed. Full suite deferred for this experiment.
Four runs reused the same 83,656-entry manifest, 4K DLSS Performance,
FG and DirectX debug off, 60 FPS cap. All completed without lost events
or logged errors. One indirect drop warning in each control. No obvious
corruption in sampled images. No claim of per-draw equivalence.

| DLSS +3 to +140 s | Off A | On A | On B | Off B |
|---|---:|---:|---:|---:|
| Entry ms | 534.8 | 518.4 | 495.9 | 542.1 |
| Inclusive >35/40/50 ms | 13/6/3 | 8/3/2 | 11/3/2 | 10/4/2 |
| Excluding [120.85,121.05) | 11/5/2 | 6/2/1 | 9/2/1 | 8/3/2 |
| Gameplay frames | 7900 | 7920 | 7898 | 7899 |
| Average FPS | 57.76 | 57.91 | 57.74 | 57.74 |
| 1% / 0.1% low | 33.62/22.52 | 35.22/25.35 | 33.91/24.92 | 33.60/22.17 |
| P95/P99 ms | 20.83/24.79 | 20.72/24.48 | 20.92/25.37 | 20.90/24.99 |
| Worst ms | 56.281 | 55.805 | 50.221 | 75.079 |
| Band share | 46.18% | 45.77% | 46.49% | 45.94% |
| Excess above 35 ms | 76.732 | 36.180 | 41.411 | 80.887 |
| 227-list burst ms | 49.862 | 43.838 | 50.221 | 75.079 |

Pooled gameplay counts fell from 19/8/4 to 15/4/2. The reversed
comparison added one frame above 35 ms. Excess time fell in both orders.
Sampled bind counts alone cannot establish use of the fast path.
