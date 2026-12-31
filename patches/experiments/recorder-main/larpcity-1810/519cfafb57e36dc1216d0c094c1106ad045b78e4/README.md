# In-place ray-tracing sizing experiment

[Upstream geometry sizing and test fixes](https://git.larpcity.xyz/larpcity/larp/commit/519cfafb57e36dc1216d0c094c1106ad045b78e4)
from #1810. Exact diff from 948d0b18 through 519cfafb. The review
endpoints returned 404. The merge on the later base returns a refusal
from size_job. Use the original feature branch signature for this base
whose host_sizes is infallible. Neither instance page reuse nor the
destination index is included.

Apply only compat-01d42d5/integration.patch to the shared table baseline
0dce4ff72edc3df04f3196b36946edde78bee130. Resulting tree
8633bf891635afcae0a8391d654641b8edaf1bf5. Only context around one
manifest test and one documentation row differs. No new production
unsafe or lifetime extension. Pending addresses are restored after the
synchronous query. LARP_RT_SIZE_IN_PLACE defaults on only in this
experiment. Safe Mode or 0 restores the allocation. Runtime only.
Do not include in the selected stack without matched gameplay evidence.

Locked tests passed for host_sizes_tests (13, two timing tests ignored),
runtime_knobs (3), pipeline_sources (3), and safe_recovery_copies_rt_sizing_inputs.
Run cargo test --locked --release -p larp-gpu --lib bench_rt_size_inputs
-- --ignored --nocapture with no other workload. Median of seven runs
of 10,000 mock queries each, copy first then in place, milliseconds.

| Geometries | Copy | In place |
|---:|---:|---:|
| 1 | 1.0319 | 0.6519 |
| 16 | 6.3785 | 5.5116 |
| 128 | 47.1429 | 46.3121 |

The benchmark omits device work. The measured hitch spent only 0.472 ms
in all sizing work combined. No gameplay or end-to-end benefit claimed.
No full regression or deployment.
