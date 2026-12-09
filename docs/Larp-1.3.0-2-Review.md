# LARP 1.3.0-2 integration review

The custom branch starts from CNF-Larp-Custom main at `9fba90268b8a5ce4ce8c2476c61edd16cdcdaec4`. The source combines upstream main `c63f5980c2b0a03781ec5b8a0fb6079ca1138ec4` with the previous validated CNF source `b5102f7f0cacf4db9e689946b5f32a279bc14c06` using a reviewed three-way merge. Both parents remain in the published history. The six release ports and test adaptations follow in order. [Source checkpoint](../configuration/larp-1.3.0-2-source.json) · [Upstream base](https://github.com/larpcity/larp/commit/c63f5980c2b0a03781ec5b8a0fb6079ca1138ec4) · [v1.3.0 release](https://github.com/larpcity/larp/releases/tag/v1.3.0)

## Official release comparison

The release branch was pinned at `f2d29fea48a920b608c2e750d25ebfe06e0288c2`. Two changes arrived in main together in [#4420](https://github.com/larpcity/larp/pull/4420). Five other changes matched the patch IDs of ports already in our validated source. The remaining six were imported. No active patch was retired.

| Official release input | Disposition |
| --- | --- |
| [descriptor-table-short-list adeaab51](https://github.com/larpcity/larp/commit/adeaab51ddad62aedc5e7986df6c4bee81237954) | Retained existing port |
| [descriptor-table-shape fe21e45c](https://github.com/larpcity/larp/commit/fe21e45c26159c16ba22befc151ea59c7ca0d318) | Retained existing port |
| [rectangle-vertex-bounds fab4a9d7](https://github.com/larpcity/larp/commit/fab4a9d7075bf4a44bd4f47987697f9efc361297) | Retained existing port |
| [shader-heap-advisor-executable f9ee765c](https://github.com/larpcity/larp/commit/f9ee765c460261d08a86ab367d5c67673c9ccbfa) | Retained existing port |
| [shader-heap-advisor-quoting fd10f93f](https://github.com/larpcity/larp/commit/fd10f93fa87f38918262fceeae25e90899908514) | Retained existing port |
| [streamline-bumper-flicker-3838 5ad87b68](https://github.com/larpcity/larp/commit/5ad87b6889ad068022d38de700f83f7eab65415b) | Already upstream through #4420 |
| [missing-fg-runtime-4191 f2d29fea](https://github.com/larpcity/larp/commit/f2d29fea48a920b608c2e750d25ebfe06e0288c2) | Already upstream through #4420 |
| [crash-register-diagnostics a0507454](https://github.com/larpcity/larp/commit/a0507454a6d12d069e0c0834d436256d9ab896b9) | Imported |
| [spatial-init-diagnostics 92d7b572](https://github.com/larpcity/larp/commit/92d7b57255d7dead48d63d8c50e5b8cddc835a4e) | Imported |
| [known-shader-warning-summary 5dcff1e0](https://github.com/larpcity/larp/commit/5dcff1e030591b0579af6af1a020c4ce200ca506) | Imported with separate compatibility patch |
| [release-log-bundling 4448d78e](https://github.com/larpcity/larp/commit/4448d78e9ca121a653e42fb2a511ed5f0bb64635) | Imported with separate compatibility patch |
| [startup-hardware-header 6bb01476](https://github.com/larpcity/larp/commit/6bb01476a28032259a7e0bf751eca6345276f0a0) | Imported |
| [release-diagnostics-docs b39764cd](https://github.com/larpcity/larp/commit/b39764cdbddf7f2c216337a95243b5d152a4842a) | Imported |

## Selected integrations

- [#1983](https://github.com/larpcity/larp/pull/1983) at [58ffd08fe5e5](https://github.com/larpcity/larp/commit/58ffd08fe5e5a48f8effcd4e542c4a09e5b0a66d). Follow-up leaves the PSO blob writer unpinned and removes the background EcoQoS throttle. Existing scheduler and XMA rules remain.
- [#759](https://github.com/larpcity/larp/pull/759) at [36652e15444a](https://github.com/larpcity/larp/commit/36652e15444af9fb04342e2ead5e96f88f2952fa). Rebased PR. The FP16 lowering file is byte-identical. Retain the hardware-gated default, float-mode and NVIDIA cache identity contributions.
- Historical dispositions for #432, #2811, #1413 and the other archived inputs were carried forward. New heads on the already omitted #1413 and #432 did not reactivate those patches.
- DILIH main remained at 6b9db2a. The selected fork PR heads were unchanged. The full 1.2.4.2 fork code uses different DirectStorage wake and heap-ahead defaults. The CNF stack keeps its selected scheduler, staging and heap policy, including opt-in heap preallocation. The fork’s own A/B found its reported heap-ahead gain within run-to-run variation. [DILIH source](https://github.com/RicerBoy/DropItLikeItsHot/commit/6b9db2a4802ac8b3e6b37de1fcd857bc67524cd3)
- Existing Ray Reconstruction, the contextual F10 layouts and Super Resolution fallback preset, the shader translation cache and mesh-only multi-drop remain in the candidate.

## Integration fixes

- Streamline camera history, camera disable compatibility and validation of motion-vector scales.
- Three-way heap free list merge preserving per-kind capacities and optional DILIH preallocation.
- Shader stage key dedup while preserving mesh-only multidrop and cache leases.
- Upstream shader CFG/bitcast optimization alongside FP16 and Ray Reconstruction, including both sets of tests.
- Known-shader warning aggregation moved into the cached translation path.
- Crash log bundles appended to the existing six launchers without altering launch arguments or exit propagation.
- Updated #1983 environment help while preserving the custom environment appendix.
- The Ray Reconstruction regression tests still verify that the spatial bypass removes the PCG work and sends the original center-ray value to the sink. The upstream optimizer can coalesce the sink block.

## Performance discovery

#3726 reduced redundant vertex and index binds in a WARP fixture. #4178 showed CPU microbenchmark gains, with no clear gameplay gain in the available RTX 4080 runs. #2022 may help Windows audio scheduling under load, with mixed evidence from related builds. #4307 addresses a Series S Focus artifact on small-VRAM cards. #4020 is a separate experiment with a dedicated Streamline presentation queue. These candidates remain outside the branch. [Candidate inventory](../configuration/performance-candidates.json)

The native build manifest and its build summary record the executable, replacement shaders, workspace checks and supplemental results. Gameplay, deployment and rollback are outside this validation.

## Validation

Attempt 20261209-105349-896 passed 1423 workspace checks with 58 ignored by default and 15 supplemental checks. Native release compilation took 101.649 seconds. Checked 180 DXIL shaders and 69 shader sidecars. The executable SHA-256 is 0345A7BD045694E5B4E5FF6A1EC9140E356D4B13400D03DFF6F3AB2273B6DA04.
