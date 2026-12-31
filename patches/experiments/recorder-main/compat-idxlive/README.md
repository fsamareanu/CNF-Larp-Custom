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
