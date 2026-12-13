# Runtime performance recovery

This branch preserves the tested runtime source changes and a reusable benchmark harness.

- Public upstream base: `4be145aa9e9d46584297523860a56adea0e145de`
- Measured runtime source: `300cb4324385c66fa6f74de89a2f13b6533a2005`
- Runtime patch SHA-256: `1A322A498542E95CE0F3FFAEECD4600B172A4EA1972CA28F15F19241A54422DE`

## Restore

On a clean Windows source checkout at the pinned public base, run `git apply --check /path/to/patches/runtime.patch`, then `git apply /path/to/patches/runtime.patch`. Replay reproduced the application and crate source trees used for the measurements. Copy `Test-GameplayPerformance.ps1` to `scripts/tests` and run it with `-ValidateOnly`. Supply a private input script with `-InputScript` when benchmarking. Follow the upstream build guide to rebuild the Windows release and matching shader pack.

Runtime test settings:

- `LARP_LEGEND_MIP_RECYCLE=1`
- `LARP_LEGEND_FRESH_UPLOAD=0`

The recycler uses a bounded 96 MiB pool for retired CPU mip read buffers. Enable the two switches after any launcher environment reset.

## Benchmark protocol

Create a separate fixture and use the built-in input scripting mechanism with a locally prepared route. Gate input on pipeline warmup, use the same save and route for both arms, and retain the same image settings, frame limit, and driver-cache conditions. Keep at least 700 GiB free. Monitor the runtime log, take screenshots at 30-second intervals and retain each unique run's results. Keep third-party tools in their existing state and investigate only runtime-attributable issues.

Use the 140-second improvement test, measuring recurring frame intervals from +3 seconds after upscaler initialization. Report the entry hitch separately. Rank counts over 40 ms first, then 0.1% and 1% lows, then typical FPS. The five-minute gate is 54–60 typical FPS, at least 90% of frames in that range, 1% low at least 40 FPS and 0.1% low at least 30 FPS. Secondary targets are at least 10% fewer frames over 40 ms and at least 2 ms lower measured median latency on a matched baseline.

The rebased build passed 1,109 GPU and 344 shader tests. Two warm passes recorded 13 and 11 frames over 40 ms, up from 7 and 9 on the preceding verified revision. The corresponding 1% lows were 27.26 and 28.46 FPS, and 0.1% lows were 17.58 and 14.40 FPS. The matched upstream follow-up ended in a device hang before yielding a comparison. Performance validation is paused and the full targets remain open. The previous verified checkpoint remains in this branch's history.

Supply private fixture data and the input route locally. This branch contains source-only recovery material and no installation files or user captures.
