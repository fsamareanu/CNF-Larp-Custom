# Repeated transient descriptor tables

## Motivation

Two 116–140 s diagnostic traces showed a recurring slowdown after the
confirmed cut. At 121.05–130 s the intervals over 25 ms averaged 28.97
and 28.42 ms. The remaining intervals averaged 20.11 and 20.47 ms.
Title waits rose from 13.38 to 22.36 and 13.27 to 22.19 ms.
DXGI averaged 0.33 and 0.29 ms on the slow frames.

Match successful title waits by time to a single semaphore signal in
the interval. Intersect with the signaling thread's successful waits,
then require one matching event or semaphore during the inner wait.
Clip worker spans to that overlap up to the signal. This describes
observed correlations, not a kernel scheduling trace. For 46 and 60
slow frames the intermediary's waits overlapped for 16.69 and 16.85 ms
per frame. Its mip jobs accounted for 2.09 and 1.70 ms. Registration
lock acquisition summed to just 2.52 and 1.84 ms across those frames
by completion time. This limits the case for porting the split-read
lock change first. In the downstream signalers, 28/162 and 46/200
samples included stage_lists or list_entry. Samples are not durations.
Neither capture showed a pipeline creation wait on those signalers
during the slow-frame overlap.

## Reproduction

- [Original work by vanya890](https://git.larpcity.xyz/larpcity/larp/commit/54460a57a00c592809ab66884d8c06149d76df25)
  including the diagnostic gate and mixed-case tests through
  [2296c035](https://git.larpcity.xyz/larpcity/larp/commit/2296c035e9de44d9738899df6ef2eed1caadaa39).
  source.patch is the full-index diff from df761da5. The PR lookup
  returned HTTP 403.
- [Whole-record bounds correction by gamingwithhomie](https://git.larpcity.xyz/larpcity/larp/commit/69bdaa305e67ebf2a3993d02a4e720aea1579969)
  is mandatory. guard.patch preserves the diff from 2599d9ff.
- Apply only compat-01d42d5/integration.patch on the job timing tree
  c5d291f8c3d271cd9a138fefc3e56ba25d4b5230. Replay produces
  9ded5b619fd4d7427f504abed220b1116e1abceb. Safe Mode and manifest
  entries sit beside the existing shared table switch. Both modes
  count only whole 32-byte records. Reuse also requires alignment.
  The added unsafe unaligned load is guarded by the live heap, bounds
  and lifetime checks of the existing table walk.
- Set LARP_REPEAT_TABLE_FILL=1 in isolated user.env for the pilot,
  0 for the control (default and Safe Mode). Restart between arms.
  Recheck every raw descriptor and all counters on eligible lists.
  Mismatches retain the old walk and may pay for both checks.
  No shader or PSO description changes. Prime a new manifest because
  draw.rs is fingerprinted. The toggle is runtime-only.

Four table tests, 83 Safe Mode tests and three cache source checks
passed. The separate CPU-only mixed-pattern test passed. A 512-entry
unchanged table took 14.04 vs 29.75 microseconds in that debug test,
but changing every time took 30.12 vs 29.93. Only gameplay decides
whether to keep it.

## Warm screen

Locked release built. Clean isolated startup with extra card counters
showed 82 exact reuses and 52 fallbacks per frame in the first post-entry
sample. Remove those counters for scoring both arms. Same binary and
83,652-entry manifest, descriptor stripes 2, only user.env changed.
The graphics resident count was 5,777 off and 5,780 on. Score seconds
3–140 with [120.85,121.05) excluded only in gameplay rows.

| Metric | Off | On |
|---|---:|---:|
| World entry ms | 518.1 | 530.5 |
| Full >35/40/50 ms | 5/5/2 | 12/5/3 |
| Gameplay >35/40/50 ms | 3/3/1 | 10/3/2 |
| Gameplay FPS | 57.78 | 57.48 |
| 1% / 0.1% lows | 34.63/25.23 | 33.68/23.95 |
| P95 / P99 ms | 20.93/24.64 | 21.28/25.10 |
| Worst gameplay ms | 56.198 | 52.025 |
| Gameplay share at 54–60 FPS | 44.74% | 45.50% |
| Excess beyond 35 ms | 42.000 | 55.992 |
| 227-list frame ms | 46.532 | 43.183 |
| 121.05–130 s mean ms | 19.87 | 19.87 |
| 121.05–130 s over 25 ms | 23 | 21 |

No lost events, logged errors, post-entry warnings or obvious screenshot
corruption. The worst frame fell but more frames were slow. Leave this
experimental. No reverse pair or full regression suite after the failed
screen. Restored baseline source, fixture binaries and user.env.
