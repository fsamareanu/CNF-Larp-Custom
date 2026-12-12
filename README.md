# Runtime performance recovery

This branch preserves the runtime source changes and benchmark harness from the December 13 checkpoint.

- Public upstream base: c2f2cc1216ba84116b5934745893b9a4e866099f
- Measured runtime source: 76c0be5bf0d4c613f15186839a4dd04019f1b449
- Display helper source commit: 764cd8ac9
- Runtime patch SHA-256: `8B8C6DA1353308D5A092F6572E9708AD540282DBC6DB6CF371FEC76BAD96B27F`
- Measured executable SHA-256: 9C5D3A5D5F1454B1AE7686BBF514201ED9A2637DD89A1E22FE9FA38BD43BAEEC
- Matching replacement output contained 155 files.

## Restore

On a clean Windows source checkout at the pinned public base, run `git apply --check /path/to/patches/runtime.patch`, then `git apply /path/to/patches/runtime.patch`. The patch was verified against the source used for the measured executable. Copy the two test scripts to `scripts/tests` and run each with `-ValidateOnly`. Follow the upstream build guide to rebuild the Windows release and matching shader pack. Use the upstream toolchain and separately supplied inputs. Native builds can differ in hash when toolchains or build paths differ.

Runtime test settings:

- `LARP_LEGEND_MIP_RECYCLE=1`
- `LARP_LEGEND_FRESH_UPLOAD=0`

The recycler uses a bounded 96 MiB pool for retired CPU mip read buffers. Enable the two switches after any launcher environment reset.

## Benchmark protocol

Create a separate fixture and use the built-in input scripting mechanism with a locally prepared route. Gate input on pipeline warmup, use the same save and route for both arms, and retain the same image settings, frame limit, and driver-cache conditions. Keep at least 700 GiB free. Monitor the runtime log, take screenshots at 30-second intervals and retain each unique run's results. Keep third-party tools in their existing state and investigate only runtime-attributable issues.

Use the 140-second improvement test, measuring recurring frame intervals from +3 seconds after upscaler initialization. Report the entry hitch separately. Rank counts over 40 ms first, then 0.1% and 1% lows, then typical FPS. The five-minute gate is 54–60 typical FPS, at least 90% of frames in that range, 1% low at least 40 FPS and 0.1% low at least 30 FPS. Secondary targets are at least 10% fewer frames over 40 ms and at least 2 ms lower measured median latency on a matched baseline.

The same-build warm controls recorded 9 and 13 frames over 40 ms. The warm recycler runs recorded 7 and 9, with world-entry peaks of 565.595 ms and 482.572 ms respectively. The first-use upload experiment recorded 19 and is disabled. Full performance targets remain open. No latency capture was collected in this benchmark round.

Supply private fixture data and the input route locally. This branch contains source-only recovery material and no installation files or user captures.
