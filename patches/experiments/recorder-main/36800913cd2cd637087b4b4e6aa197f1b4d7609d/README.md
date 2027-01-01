# Stage access reuse on RecorderMain

The 227-list handoff showed a worker binding already-created pipelines
before signaling. Test whether recording the same access flags under
the list lock on repeated binds contributes to this cost.

[Access reuse](https://git.larpcity.xyz/larpcity/larp/commit/21c5290a5840e70cc43135c3a7a52f13c0f622b9)
and [report every potential write](https://git.larpcity.xyz/larpcity/larp/commit/36800913cd2cd637087b4b4e6aa197f1b4d7609d)
by gamingwithhomie. The commit-to-PR endpoints returned 403. The fetched
main tree retains the write guard. source.patch is the full-index diff
from 52489175017a73086b7edfd1cc6780c1e249c3ff through 36800913.

Apply only compat-01d42d5/integration.patch to the job timing tree
c5d291f8c3d271cd9a138fefc3e56ba25d4b5230. Result verified by replay:
5ede2036e2a85fa919376099b77957f4228bfbe0. Context accounts for the
recorder's stage timer and the existing single-word-table switch.
Added and removed lines match the upstream diff in order.

Read-only stages reuse flags under a recording identity. List reset
changes the identity. New accesses and potentially writing stages must
still report. No new unsafe code. Leave first-bind protection intact.
LARP_REUSE_STAGE_NOTES defaults on in the pilot, Safe Mode off.
Set 0 or 1 in the private user.env only. Runtime-only switch, no change
to shader code or pipeline descriptions. Prime the manifest separately
because draw.rs is fingerprinted. Not enabled in the working baseline.

Locked release built. Three stage tests, 83 Safe Mode tests and three
pipeline source checks passed. The first Safe Mode runs had 20 failures
when their scratch directory was inside a repository. Moving TEMP and
TMP to an isolated directory outside any checkout satisfied the marker
guard without altering tests. The separate debug-profile synthetic check
passed. Median time for one million repeated updates was 55.442 ms off
and 18.947 ms on. Do not extrapolate these numbers to gameplay.

## Warm 3–140 s comparison

Same executable, 83,652-entry warm manifest, 5,777 resident graphics
pipelines, original draw history and descriptor mode 2. Only user.env
differed in the fixture inventory. Gameplay omits [120.85,121.05).

| Metric | Off | On |
|---|---:|---:|
| World entry ms | 474.4 | 521.7 |
| Full >35/40/50 ms | 9/5/2 | 12/6/2 |
| Gameplay >35/40/50 ms | 8/4/1 | 10/4/1 |
| Gameplay FPS | 57.85 | 57.80 |
| 1% / 0.1% lows | 34.53/24.20 | 33.45/23.65 |
| P95 / P99 ms | 20.72/24.56 | 20.93/25.05 |
| Worst gameplay (227 lists) ms | 54.787 | 57.359 |
| 54–60 FPS | 46.39% | 43.90% |
| Excess over 35 ms | 50.616 | 61.227 |

Slow binds in that frame totaled 40.397 and 33.536 ms across parallel
workers. Within those, slow pipeline calls with no prior use took 29.071
and 23.700 ms. Neither frame reported a pipeline creation wait. The
lower aggregate worker cost did not shorten the critical path. No errors,
lost events or obvious screenshot corruption. Both logs included queue
warnings. No reversed pair or full regression suite for a failed screen.
Restored the instrumented baseline source and executable.
