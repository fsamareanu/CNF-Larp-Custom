# Submission and texture performance replay

The source inputs below apply to the clean replay at `7635eb8db22783073ef96ad682f90cc3e28a20fa`, based on GitHub main `1670208acf3d7b094afb045a5df896767d4304bf`. Each active patch has one source commit. Compatibility patches apply directly and carry the complete adapted change. The upstream archives for #5706 and #3570 are the original diffs for comparison and provenance.

| Active patch | Provenance |
| --- | --- |
| [#5119 uploaded-copy safety](compat-PR5119/compat-PR5119-uploaded-copy-safety.patch) | [GitHub #5119](https://github.com/larpcity/larp/pull/5119), [archived diff at `07547dd`](PR5119-07547dd.patch). The subsequent #5400 compatibility patch restores #5119's original staged-copy selection and preserves #5707's direct uploads. |
| [#4258 detiling workers](PR4258-01b7029.patch) | [GitHub #4258](https://github.com/larpcity/larp/pull/4258), head `01b7029f9cd9a7b7302c595b7404639e88e56a3b`. Applies unchanged. |
| [#5706 FIFO submission](compat-PR5706/compat-PR5706-submit-ahead.patch) | [GitHub #5706](https://github.com/larpcity/larp/pull/5706), head `b50dda3fb28672366a580b8dd23749a2475da043`. Preserves existing runtime-only registrations. |
| [#3570 submission hot paths](compat-PR3570/compat-PR3570-submit-hotpaths.patch) | [GitHub #3570](https://github.com/larpcity/larp/pull/3570), head `0a2981fd17adf1dad43aba3348c6f72136eb40d0`. Retains mip trimming, registry publication, arena refill, and unmet-wait batching boundaries. |
| [Descriptor test API repair](../../standalone/CNF-Larp-Custom/descriptor-test-regions-api.patch) | No production code changes. |
| [NGX default preset alias](../../standalone/CNF-Larp-Custom/dlss-sr-preset-ngx-default.patch) | Accepts the advertised SR label as preset 0, leaves blank overrides unset, and verifies the RR entry in the settings test. |

Copy the patch files outside the checkout before replaying onto a base that does not include them. Set `$patches` to the copied `patches` directory and apply from the source root.

```powershell
git apply --index "$patches/larpcity/larp/compat-PR5119/compat-PR5119-uploaded-copy-safety.patch"
git apply --3way --index "$patches/larpcity/larp/PR4258-01b7029.patch"
git apply --index "$patches/larpcity/larp/compat-PR5706/compat-PR5706-submit-ahead.patch"
git apply --index "$patches/larpcity/larp/compat-PR3570/compat-PR3570-submit-hotpaths.patch"
git apply --index "$patches/standalone/CNF-Larp-Custom/descriptor-test-regions-api.patch"
git apply --index "$patches/standalone/CNF-Larp-Custom/patch-history-guidance.patch"
git apply --index "$patches/standalone/CNF-Larp-Custom/dlss-sr-preset-ngx-default.patch"
git apply --index "$patches/standalone/CNF-Larp-Custom/windows-profile-sync.patch"
git apply --index "$patches/larpcity/larp/PR3072-03ef5e8.patch"
git apply --index "$patches/larpcity/larp/PR4969-3d7d7fa.patch"
git apply --index "$patches/larpcity/larp/compat-PR5104/compat-PR5104-reap-offload.patch"
git apply --index "$patches/larpcity/larp/PR4404-1bf34e8.patch"
git apply --index "$patches/larpcity/larp/PR5408-19e1b10.patch"
git apply --index "$patches/larpcity/larp/PR3291-2b866a5.patch"
git apply --index "$patches/larpcity/larp/compat-PR5479/compat-PR5479-mip-waves.patch"
git apply --index "$patches/standalone/CNF-Larp-Custom/updater-cheat-sheet.patch"
git apply --index "$patches/standalone/CNF-Larp-Custom/larpcity-source-host.patch"
git apply --index "$patches/larpcity/larp/compat-PR3571/compat-PR3571-upload-heaps.patch"
git apply --index "$patches/larpcity/larp/compat-PR5510/compat-PR5510-shader-lowering.patch"
git apply --index "$patches/larpcity/larp/compat-PR4991/compat-PR4991-resident-clzero.patch"
git apply --index "$patches/larpcity/larp/compat-PR5708/compat-PR5708-driver-cache-quiet.patch"
git apply --index "$patches/larpcity/larp/compat-PR2253/compat-PR2253-early-copy-queue.patch"
git apply --index "$patches/larpcity/larp/compat-PR1945/compat-PR1945-mapped-catalogs.patch"
git apply --index "$patches/larpcity/larp/PR4595-ccd0df8.patch"
git apply --index "$patches/larpcity/larp/compat-PR4595/compat-PR4595-runtime-settings.patch"
git apply --index "$patches/larpcity/larp/compat-PR5400/compat-PR5400-owned-slab-reservations.patch"
git apply --index "$patches/larpcity/larp/PR4123-98afe78.patch"
git apply --index "$patches/larpcity/larp/PR1998-5345a1c.patch"
git apply --index "$patches/larpcity/larp/PR5404-754d68f.patch"
```

`LARP_SUBMIT_AHEAD` defaults to off. Setting it to `1` opts into the FIFO worker when late submission is available. `LARP_GPU_TIMING=1` disables the worker. The remaining patches add no launcher switches.

## Descriptor recording, mip reads, and allocator cleanup

- [#3072](https://github.com/larpcity/larp/pull/3072) at `03ef5e8` skips unused descriptor slots and repeated lookups on the recording path.
- [#4969](https://github.com/larpcity/larp/pull/4969) at `3d7d7fa` speeds up eligible title reads of unsent mips with AVX2. The existing fallback stays available.
- [#5104](https://github.com/larpcity/larp/pull/5104) at `4142545` offloads finished leases and held resources to the existing reaper. The compatibility patch reconciles the existing release outside the pool lock and leaves FIFO submission and its fences intact. The original diff is kept for provenance.

These changes add no launcher switches or shader-cache inputs. The reaper still uses the existing release setting, budget limit, and inline fallback.


## Mip recording, command-list overhead, and pipeline startup

- [#4404](https://github.com/larpcity/larp/pull/4404) at `1bf34e8` indexes mip destinations during large streaming bursts and batches compatible resource transitions.
- [#5408](https://github.com/larpcity/larp/pull/5408) at `19e1b10` changes list-state access, caches texture lookups per barrier call, and batches sparse unmaps.
- [#3291](https://github.com/larpcity/larp/pull/3291) at `2b866a5` shares pipeline analysis and skips existing warm blobs while retaining manifest accounting.
- [#5479](https://github.com/larpcity/larp/pull/5479) at `63ff0f2` detiles eligible mips on the GPU. The compatibility patch schedules these copies as destination writes in #4404's waves. Each dispatch still transitions its own scratch buffer and retains it through submission completion. Unsupported formats and failed GPU preparation use the CPU path.

These changes add no launcher switches and leave translation and pipeline cache identities unchanged. GPU detiling compiles its own compute pass at runtime.

## Upload heaps, shader lowering, and CLZERO queries

- [#3571](https://git.larpcity.xyz/larpcity/larp/pulls/3571) retains extra empty system-memory heaps for up to a 60-second idle grace period, serializes slow-path creation by heap kind, and uses 16 MiB texture and piece staging arenas. Card heaps retain their immediate release behavior.
- [#5510](https://git.larpcity.xyz/larpcity/larp/pulls/5510) enables shorter half narrowing and eligible NVIDIA wave32 mesh lowering by default. It preserves existing deferred mesh allocation for shaders whose counts are computed in the body. Hoisting uses bit 128 of `LARP_SHADER_OPT`. No launcher changes are needed. The two off switches are `LARP_F16_SHORT=0` and `LARP_MESH_GROUP=0`. Shader translation changes require the new cache identity.
- [#4991](https://git.larpcity.xyz/larpcity/larp/pulls/4991) tries the resident writable-page query on a region-cache miss. It keeps #4396's region cache and the VirtualQuery fallback, and bounds reuse in a separate resident-run slot. Existing query timing continues to describe VirtualQuery calls.
- [#5708](https://github.com/larpcity/larp/pull/5708) at `3a76393` adds the opt-in `LARP_DRIVER_CACHE_QUIET=1`. The compatibility patch preserves existing runtime-only registrations and uses the original NVIDIA DXCache path matching. The sample exposes the opt-in as a comment.

- [#2253](https://github.com/larpcity/larp/pull/2253) at `d8a71f4` starts COPY uploads before textures. The port preserves direct-write epoch cuts, sparse tile ordering, graphics readbacks, batching, and FIFO submission. It adds no runtime switch.
- [#1945](https://github.com/larpcity/larp/pull/1945) at `2fe0eca` maps clean Windows pipeline catalogs by default, with a copy fallback for torn records, mapping failures, or `LARP_CATALOG_MMAP=0`. The catalog format, warm-manifest behavior and shader identity are preserved.
- [#4595](https://github.com/larpcity/larp/pull/4595) at `ccd0df8` applies unchanged. Its optional non-sparse geometry slab size and fence-settled empty-slab reclaim are documented separately. Both retain upstream defaults.

## Copy allocation and rendering fixes

- [#5400](https://github.com/larpcity/larp/pull/5400) at `ce9e21d` retains zeroed slabs for GPU-owned and mirrored buffers. Its [compatibility patch](compat-PR5400/compat-PR5400-owned-slab-reservations.patch) reserves budget for pending heap allocations and returns the charge when allocation fails or the new heap goes unused. Uploaded objects follow #5119, with the existing #5707 direct upload when eligible. The [original diff](PR5400-ce9e21d.patch) is archived for provenance.
- [#4123](https://github.com/larpcity/larp/pull/4123) at `98afe78` corrects thick texture layouts. [#1998](https://github.com/larpcity/larp/pull/1998) at `5345a1c` corrects texture handling in the GPU backend.
- [GitHub #5404](https://github.com/larpcity/larp/pull/5404) at `754d68f` reuses card-heap ranges for eligible CopyThrough buffers and falls back to a committed buffer when necessary.

These changes add no runtime settings. The launcher documents where existing direct-upload switches take effect.
