# Full LarpCity #1810 screen

[Upstream source](https://git.larpcity.xyz/larpcity/larp/commit/519cfafb57e36dc1216d0c094c1106ad045b78e4)
and [review](https://git.larpcity.xyz/larpcity/larp/pulls/1810). Earlier review
API requests returned 404. Use the original feature branch as the sizing
signature matches this base. The later upstream merge has different refusal
handling. Full Git diff with binary and full-index options from fc010db4
to 519cfafb. Apply once instead of the parent sizing-only experiment.
No adaptations. Instrumented c5d291f8c3d271cd9a138fefc3e56ba25d4b5230
replays to 07490239fc40915bfd6fbd1973c6abdc3aece307.

Set LARP_RT_INSTANCE_PAGES, LARP_RT_PREVIOUS_DEST and LARP_RT_SIZE_IN_PLACE
together to 0 or 1 in private user.env. Defaults on in this pilot.
No shader or pipeline description changes. Same executable, 83,652-entry
manifest, 4K DLSS Performance, FG off, 60 cap and profile with bindphases
and psouse. Order off A, on A, on B, off B. Seconds 3–140 with only
[120.85,121.05) omitted for gameplay. No lost events or logged errors.
The indirect mesh warning occurred in both A runs. No obvious corruption
in sampled screenshots. 354 targeted tests passed, 12 ignored by default.
No full workspace suite for a rejected experiment.

| Metric | Off A | On A | On B | Off B |
|---|---:|---:|---:|---:|
| Entry ms | 490.7 | 522.5 | 493.7 | 509.4 |
| All >35/40/50 ms | 9/4/1 | 6/3/2 | 11/3/2 | 8/4/1 |
| Gameplay >35/40/50 ms | 7/3/1 | 4/2/1 | 9/2/1 | 7/3/0 |
| FPS | 57.57 | 57.71 | 57.77 | 57.87 |
| 1% / 0.1% lows | 33.59/25.13 | 34.71/25.96 | 34.04/23.87 | 34.42/25.54 |
| P95 / P99 ms | 21.20/25.76 | 20.94/24.95 | 20.80/24.73 | 20.74/24.75 |
| Worst gameplay ms | 52.485 | 59.464 | 69.537 | 43.813 |
| 54–60 FPS share | 45.63% | 44.70% | 45.55% | 46.49% |
| Excess over 35 ms | 38.535 | 34.517 | 55.492 | 33.425 |
| 227-list frame, RT preparation ms | 5.324 | 5.613 | 5.576 | 5.476 |
| RT recording ms | 6.016 | 5.306 | 6.845 | 5.404 |
| Submission 5 to 6 gap ms | 10.13 | 21.84 | 30.23 | 9.44 |

Keep experimental. Gameplay >35 fell only from 14 to 13. Timing sums
are completed events on a single RT worker. The gap uses the title
execute markers, not GPU fences. In On B the last RT batch ended
30.09 ms into the frame. Submissions five and six started at 33.81 and
64.04 ms. Worker 44664 still emitted compute bind samples during the
gap. This selection cannot identify the sender. Compare the full worker
chain before attributing the gap to RT, scheduling or the driver.
