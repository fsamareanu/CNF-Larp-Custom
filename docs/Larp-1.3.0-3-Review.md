# LARP 1.3.0-3 integration review

The final preview uses snapshot `20261209-140256-270-37203b0ad13b`. It removes both integrated revisions of #1874 after isolating the water-volumetrics pipeline regression. #759 stays pinned at `4b3ff97d`. The entries below record the first candidate. [Final source checkpoint](../configuration/larp-1.3.0-3-without-1874-source.json) · [Final build summary](https://github.com/fsamareanu/CNF-Larp-Custom/blob/snapshots/build/20261209-140256-270-37203b0ad13b/build-summary.txt)

The candidate starts from validated snapshot `20261209-110052-521-9eac15c50c77` and includes LARP main through `9e67deae`. The [source checkpoint](../configuration/larp-1.3.0-3-source.json) records exact pins, compatibility patches, and source identities. The DirectStorage failure-path fix in the new base drains decoded buffers after disk-store startup failure. The DILIH queue ordering, wake policy, staging bounds, per-worker reads, and real-time priority remain in place. [Upstream base](https://github.com/larpcity/larp/commit/9e67deae61b30935407fdf248085f8a98af71c78) · [DirectStorage #3292](https://github.com/larpcity/larp/pull/3292)

| Integration | Review |
| --- | --- |
| LARP #1874 at `9b8770f8` | Refreshed descriptor join analysis and fixtures. Retained PTFX, native FP16 and Ray Reconstruction. [Pinned revision](https://github.com/larpcity/larp/commit/9b8770f89e1a6f9abaa119f56a66a6c5468194a0) |
| LARP #759 at `4b3ff97d` | Updated half/integer bitcast eligibility in the rebased optimizer. The native FP16 probe, the default mask `1151`, and per-device cache identities remain. [Pinned revision](https://github.com/larpcity/larp/commit/4b3ff97db9046743170965398ebc18baf63212a5) |
| LARP #4258 at `4a2f9c3d` | Added texture detiling workers and tail work stealing. Kept the 2 MiB per-thread scratch cap and existing texture layouts. The reported startup-frame improvement was measured under Proton on other hardware. [Pinned revision](https://github.com/larpcity/larp/commit/4a2f9c3d71d890d39cc0305ca952ecedd5484872) |
| Yahiake #7 at `72459abb` | An older frame can no longer reset the newer frame’s pipeline wait budget. #1643 still applies only to eligible mesh pipelines. [Pinned revision](https://github.com/Yahiake/larp/commit/72459abbaa5032a4625e8fbb4c810d34354f98dd) |
| DILIH #261 at `844a8504` | Ported compute PSO deferral and dispatch promotion. The existing worker cap, current priority and shader deduplication are retained. The combined fork benchmark also changed worker sizing and sorting, so its timings cannot be attributed to this port. [Pinned revision](https://github.com/RicerBoy/DropItLikeItsHot/commit/844a85043fe482ffde43c3158ecb6292934ff338) |

## Runtime configuration

`LARP_PSO_DEFER_UNUSED_COMPUTE=1` opts in. One opt-in run records dispatch history in the existing pipeline cache. With that history, a later run can defer compute pipelines it has never observed. A cold start without dispatch history still waits for the normal startup set, and explicit preload bypasses deferral. The option is commented in the sample. For an RTX 4090 and i9-13900K comparison, leave it off for the baseline and compare startup and first-use stalls with otherwise identical caches and settings.

## Replay

The immutable source snapshot includes both the previous validated source and the pinned upstream revision in its ancestry. From the checkpoint's two-parent integration commit, apply the listed compatibility patches in `compatibility_order` and compare the resulting Git tree with `source_tree`. Original PR diffs remain in the source repositories' folders. The compatibility diffs describe the changes against this particular source stack.

The focused descriptor regression matched all three shader paths on the RTX 4090. WARP refused the forced-wave-size widened shader and matched the uniform and split-join paths, as allowed by the upstream test.

## Validation

Attempt 20261209-122118-486 passed **1460 workspace tests** (58 ignored by default) and **15 supplemental D3D12/DXC checks**, including both submission-mode checks. Release compilation took 98.858 seconds. The executable, all 180 DXIL replacements and 69 shader sidecars were checksum-verified.

The compatibility replay reproduced source tree b685dde188f73d323258a67cd47fd0b58ff55b2e. The executable SHA-256 is 607C9810E6A9284E0592DF80A6821047FC2B7C87D584E7D91AADBE4AF1EE019E. Gameplay startup and world-load hitch improvements await A/B testing.
