# Reserve minimum dependency capacity (rejected)

Standalone on [01d42d5](https://git.larpcity.xyz/larpcity/larp/commit/01d42d501e2310af5358f2f4069841a8da525b05). Related [review 1447](https://git.larpcity.xyz/larpcity/larp/pulls/1447) defers Touch construction. The comments endpoint returned 404. This local experiment changes only allocation when construction occurs. No new flag or cache change.

In the earlier full capture, 233 of 235 presenting-thread CPU samples in HashMap::insert or RawTable::reserve_rehash had Touch::of among the four saved callers. This is a sample count, not elapsed time. Reserve a lower bound on distinct keys using the largest known input map. Never sum overlapping sets or assume distinct shadow owners have distinct buffers.

Replay integration.patch via git apply. Verified input and output trees

- RecorderMain dde2b45720b117c6543ae1ab24c3d0d073de3029 to b7577a8e3650ee3e18c48eb9276a1c6ab594c4f9
- Without feed timing dfce670be0f5d2ecd976e851cf0b6ffd0fe45523 to cd24b2edc03e5e33d18a2b735cb71045938d5c10
- Instrumented 76ab3db4fe9170698269e60fe07fd8fecfe9c99d to 0887e214c7d106ae06a7c38541ece6c012ec0f93

Locked release built. Dependency tests (touch, cross_queue, held_set, early_feed_range, meet_orders) passed 69, ignored 3. Warm 4K DLSS Performance, FG off, 60 cap, presentation and dispatchsample, 3–140 seconds. Same 83,659 manifest entries and 4,083 resident graphics. No logged errors or visible corruption in periodic screenshots.

| Metric | Control | Reserved |
|---|---:|---:|
| Entry window maximum ms | 474.6 | 527.6 |
| Frames over 35/40/50 ms | 7/3/2 | 7/4/2 |
| Excess over 35 ms | 53.907 | 69.015 |
| Worst ms | 53.737 | 61.262 |
| FPS | 58.29 | 58.17 |
| 1% / 0.1% lows | 35.18/24.19 | 35.24/22.95 |
| P95/P99 ms | 20.19/24.68 | 20.46/24.05 |
| In band % | 47.63 | 46.32 |
| Presenting thread execute calls | 60819 | 60596 |
| Total execute ms | 28954 | 28266 |
| Execute P95/P99 µs | 1159/1766 | 1151/1751 |

Call totals are inclusive, selected by completion timestamp. A small reduction in aggregate execution time with different call counts does not establish a pacing benefit. No reversal or promotion. Restored the matched source and executable.
