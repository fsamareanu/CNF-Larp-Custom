# Custom runtime environment variables

The following behavior was checked against the integrated source for pinned attempt `20261207-081703-479`. Defaults apply when the variable is unset. The sample launcher may explicitly override them.

| Variable | Default | Accepted values and behavior |
| --- | --- | --- |
| `LARP_PIPELINE_WAIT_MS` | Off | A positive integer enables a per-frame wait budget in milliseconds for eligible non-lasting graphics pipelines. Zero, absent, or invalid input keeps the default wait path. Critical culling and lasting pipelines retain their full waits. |
| `LARP_PIPELINE_WAIT_MULTI_DROP` | Off | With a positive `LARP_PIPELINE_WAIT_MS`, `1`, `true`, `on`, or `yes` allows repeated cross-frame skips only for in-flight non-lasting mesh pipelines (#1643). Same-frame retries use #1642; non-mesh and lasting pipelines retain cross-frame blocking protection. |
| `LARP_COLOUR_FIRST` | Off | Set `1` to give eligible unblended color passes over a depth prepass the lasting wait policy. Quad variants retain their existing policy. |
| `LARP_ASYNC_SUBMIT` | On | `0` or `off` disables the asynchronous FIFO GPU submission worker. This worker requires late submission, so the GPU timing mode also bypasses it. |
| `LARP_EARLY_COPY_FLUSH` | On | `0` or `off` disables immediate copy-queue fence signaling. This switch is independent of asynchronous submission. |
| `LARP_XMA_PRIORITY` | `1` | Windows XMA decoder thread priority. Integers clamp to `-2..2`, `0` is normal, and absent or invalid input uses above-normal priority (`1`). |
| `LARP_DLSS_RR_PRESET` | `default` | Selects the Ray Reconstruction model preset (`default`, `d`, `e`, or `f`). Choose Ray Reconstruction itself in F10. |
| `LARP_HDR_PAPER_WHITE` | `150` | SDR UI paper white in nits for HDR10 output. The runtime clamps values to `80..500`. |
| `LARP_REFUSE_PIPELINES` | Unset | Compute retry diagnostic. A comma-separated list of 16-digit shader hashes simulates normal-path pipeline refusal. Append `:all` to a hash to refuse the conservative retry as well. |

The default-on performance switches accept trimmed `0` and case-insensitive `off`. They are read once per process.

The enhanced RR branch documents its live startup overrides, defaults and dependencies in [Ray Reconstruction](Ray-Reconstruction.md).
