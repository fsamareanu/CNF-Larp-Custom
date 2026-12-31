# Bounded packed-index reads on RecorderMain

Adapt the [existing lease](../../../prod/de28c58fcacf14a6a1acd98688f34eb3ef2049f7/01-live-piece.patch)
inspired by [#6285](https://github.com/larpcity/larp/pull/6285) to
[LarpCity 01d42d5](https://git.larpcity.xyz/larpcity/larp/commit/01d42d501e2310af5358f2f4069841a8da525b05).
[Review 2282](https://git.larpcity.xyz/larpcity/larp/pulls/2282) concerns
the block scan length. This experiment preserves the full scan. The review
comment endpoints returned HTTP 451 and 404 respectively.

A worker in the earlier heldinfo B capture reported 12.24 ms summed reads
at 118.18 s, of which 12.21 ms were kernel calls. A batch is attributed
to its completion time and may overlap other workers.

Apply integration.patch with git apply --index on the selected input.

| Input | Output |
|---|---|
| ea358b217efc2bccdfdb56046d177e74e6f5b72f | a971b076430379912c4cf999f38fad4b0fe30f8e |
| 7e6ab229a90b680076cb203f86d3c2cd4d1bcbc2 | 7b91803ad65cfd0164c06e7b03381f1bb537aa45 |
| 9d4d225c8bd049fef694064c31696919bfb677de | fbc49498edab246be8888a09cf474f31ac755795 |

Pass the same piece identity to the header and both block readers, including
the reentrant allocation path. Preserve the current constant-view write
check. Hold the mapping guard before the piece mutex for eligible copies
up to 4 KiB. Refuse a stale identity or padding under the lease. Unmapped,
oversized and written inputs retain ordinary read handling. The extra lock
can contend. No new unsafe block, setting, shader or cache-key change.

    cargo test --locked -p larp-gpu --lib -- bvh:: pieces::tests packed_indices deferred_rect_read --test-threads=1

40 passed, 3 ignored by the suite. Compare presentation,packedreads against
the same unpatched binary configuration, keeping the warm seed fixed.
Count nested kernel time only once.

## Warm reversal

Locked release, 4K DLSS Performance M, SDR, 60 cap, FG and debug off.
Score 3–140 s after DLSS. The first candidate launch made a new manifest
and is excluded. Use that manifest with the original seed for the candidate,
and the original manifest for the control. All scored runs loaded 4,083
resident graphics pipelines and 6,765 from blobs. The two manifest identities
listed 83,652 and 83,659 entries respectively. Captures completed with
presentation and packedreads selected. No failed reads. Existing queue
warnings occurred at startup. Screenshots showed no obvious corruption.

| Metric | Control A | Lease B | Lease C | Control B |
|---|---:|---:|---:|---:|
| Over 35 / 40 / 50 ms | 11/4/2 | 8/4/1 | 12/7/1 | 8/2/1 |
| Excess above 35 ms | 68.180 | 59.023 | 92.087 | 45.930 |
| FPS | 57.99 | 58.10 | 58.37 | 57.95 |
| 1% / 0.1% lows | 33.37/23.21 | 34.82/23.60 | 33.05/21.68 | 35.12/24.55 |
| P95 / P99 ms | 20.63/25.73 | 20.68/24.77 | 20.12/24.62 | 20.66/24.85 |
| In 54–60 FPS band (%) | 45.82 | 47.36 | 48.95 | 45.67 |
| Worst ms | 56.53 | 62.28 | 72.93 | 51.24 |
| Entry window maximum ms | 496.6 | 513.1 | 546.7 | 515.8 |
| Summed packed reads ms | 1216.638 | 364.061 | 359.979 | 1224.968 |
| Kernel calls | 2039088 | 313 | 297 | 2033308 |
| 116–123 s excess above 35 ms | 27.238 | 27.144 | 26.638 | 27.714 |
| 121 s peak ms | 50.953 | 45.714 | 45.815 | 51.244 |
| Reads reported within peak ms | 0.988 | 0.349 | 0.347 | 1.091 |

The reduction in worker time replicated. The peak improvement exceeds
the difference in reported read work. Batches crossing frame boundaries,
parallel execution and scheduling prevent attributing the entire change
to this path. The whole late cluster barely moved. The second candidate
had 57.589 ms in ExecuteCommandLists at 8.23 s. Keep the experiment
available separately. Restore the control for further tests because
20 vs 19 frames over 35 ms fails the route criterion.
