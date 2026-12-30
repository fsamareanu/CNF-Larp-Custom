# Bounded mesh pipeline residency

Local experiment for [RecorderMain upstream](https://git.larpcity.xyz/larpcity/larp/commit/01d42d501e2310af5358f2f4069841a8da525b05).
Related work includes [#5242](https://git.larpcity.xyz/larpcity/larp/pulls/5242)
and the earlier [pixel experiment](../compat-pso/integration.patch).
Apply this patch independently of those alternatives. Within 24 entries
after a historical draw, retain the later of adjacent mesh variants with
matching pixel hashes. Limit extra candidates to 1,536 and respect the
existing memory guards. No new settings. Prime the matching manifest first.

Apply integration.patch to RecorderMain ea358b217efc2bccdfdb56046d177e74e6f5b72f
for tree 8e92898159474f734c5a4d1190ba03c1dfdf2a4a. After bindtimed,
material, collect and quiettitle (ee1944453113225a74bfac37d14f81379322969e)
the timed tree is 5b032c4171ece4e130f5e071bec74e94f37d16cd.

    cargo test --locked -p larp-gpu --lib -- mesh_pair_residency card_ceiling drawn_pipeline_residency commit_guard historical_lookahead first_bind

11 tests passed. Fixed 4K DLSS Performance, FG off, 60 FPS cap, seconds
3–140, same warm history. The first control was reused from an earlier
matched run. The second pair ran in reverse order.

| Run | >35/40/50 ms | Worst ms | Warmup s | Commit at 2 min MB |
| --- | --- | --- | --- | --- |
| Control B | 13/10/5 | 63.574 | 14.99 | 22673 |
| Mesh A | 10/7/4 | 53.397 | 17.24 | 22962 |
| Mesh B | 15/8/3 | 54.831 | 17.49 | 23073 |
| Control C | 16/6/2 | 72.169 | 15.24 | 22576 |

Over 35 ms fell 29 to 25, over 50 ms stayed at seven. In-play pipeline
jobs fell 30 to 20. Both mesh runs still showed a spike near 121 s
without a recorded pipeline job there. Small sample, isolated candidate.

## Combined colour-ramp screen

Applying [rampshot](../compat-rampshot/integration.patch) after the timed
tree gives 327e56356abc0133752e9b784bc5f9a6a818d4e0. 30 targeted tests
passed. Same seed, 7,749 intervals, 13/3/1 over 35/40/50 ms. Mean 56.57
FPS, P95/P99 22.550/27.177 ms. Worst 78.349 ms at 121.023 s. Keep
experimental. The count over 35 ms falls between the two mesh runs.

Title waits totalled 68.850 ms, with 0.328 ms in DXGI. Four waits on
the same semaphore accounted for 66.108 ms. The sender itself waited
16.964 and 17.792 ms on two different workers. During the latter wait,
two concurrent pipeline jobs completed in 16.004 and 23.540 ms. Both
loaded blobs. The last finished 0.447 ms before that nested wait ended.
This timing does not identify a dependency. Check the association
between requested pipeline keys and worker waits before increasing
residency again. Do not sum nested waits or overlapping job durations.
