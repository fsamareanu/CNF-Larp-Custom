# System profiling diagnostic on native NVIDIA

[Microsoft background processing modes](https://learn.microsoft.com/en-us/windows/win32/api/d3d12/ne-d3d12-d3d12_background_processing_mode)
distinguish stopping background work from disabling dynamic optimization.
Apply integration.patch to 3cc683e7b50043a35b94721d375c1344a76bab0e.
SHA-256 B75140A24C63BEE2D8A3D9901E5D7D0BAD8CB3CCBEAE5A2C7328B6EFC6B04740.
Replay tree b1022458439d877d14d4e7b28a95e2b8027a4f70.
Require LARP_D3D12_BACKGROUND=0 in isolated user.env. Only opt in with
LARP_NO_DRIVER_PROFILING=1 for this experiment. Requires Windows Developer
Mode. No new unsafe block, hot-path calls or driver profile edits.
Both runtime switches accept the same manifest for the pilot pair.
Locked release, background policy and manifest identity tests passed.
Full suite deferred. Startup log confirmed D3D12 accepted the request.

Same 83,657-entry warm manifest, 5,989 primed graphics, 4K DLSS Performance,
60 cap, FG off. Record presentation,psouse. Exclude the four documented
reset-relative cuts for gameplay. A bind here means at least 1 ms.

| Metric | Control | Disable profiling |
|---|---:|---:|
| Entry ms |597.6|619.0|
| Inclusive >35/40/50 |4/2/1|5/2/1|
| Gameplay >35/40/50 |1/0/0|1/0/0|
| Gameplay FPS |58.83|58.72|
| Gameplay 1% / 0.1% / 0.01% |38.23/30.55/26.92|37.59/31.53/26.73|
| P95/P99 ms |19.39/23.02|19.51/24.26|
| In band % |46.65|47.23|
| All binds 3–140 s |457|445|
| With prior use |302|290|
| Started during another bind of the same pipeline |12|12|
| Repeated worker ms summed, overlaps included |752.331|758.942|

Unscored manifest creation preceded this pair. No logged errors.
One indirect drop warning in control. No obvious persistent corruption
in screenshot samples. At 4.554 and 4.565 seconds the busiest worker
spent 19.122 and 23.650 ms in slow previously used binds ending in the
frame. No evidence for a repeated-use lock or global profiling change.
Leave out of the baseline. No reverse run needed for this negative probe.
