# LARP 1.3.0-4 source review

The branch starts from LARP `release/v1.3.1` at [`3c47b30bcefad3866e7e940af85f06a9c01335ea`](https://github.com/larpcity/larp/commit/3c47b30bcefad3866e7e940af85f06a9c01335ea). The [1.3.0-4 checkpoint](../configuration/larp-1.3.0-4-source.json) pins the release commit and patch order. The previous main-based checkpoint and its patch archives remain available in [commit `e52b1a0`](https://github.com/fsamareanu/CNF-Larp-Custom/commit/e52b1a0b913c3c0a0584ff4cdd545c53ac409230).

| Retained functionality | Source and adaptation |
| --- | --- |
| Medium and Large F9 panels | [#1012](https://github.com/larpcity/larp/pull/1012) followed by [#1013](https://github.com/larpcity/larp/pull/1013). The Medium panel keeps the NR Picture row and the Large panel keeps the NR indicator. The two F9 fixture helpers retain their prior test-only visibility fix. |
| DLSS 5 Neural Rendering | [#3157](https://github.com/larpcity/larp/pull/3157) including its F10 controls, live status and frame-generation handoff. The warm manifest uses the release rules plus the two NR exclusions. |
| DLSS Ray Reconstruction and F10 fixes | [Rickestrickster's RR beta](https://github.com/rickestrickster/larp/commit/ed7eb434aea522679940d969a34c752badd904e8) plus the existing F10 visibility, naming and SR fallback controls. The port uses the release's camera validation. |
| DLSS Super Resolution presets and Native FinalGather | [#3142](https://github.com/larpcity/larp/pull/3142) and [#3452](https://github.com/larpcity/larp/pull/3452) retain Auto, NGX Default and the live F10 preset row. [#1663](https://github.com/larpcity/larp/pull/1663) keeps the counted FinalGather fix at Native. |
| NVIDIA DXCache profile controls | [#4660](https://github.com/larpcity/larp/pull/4660) at [`dc321729`](https://github.com/larpcity/larp/commit/dc32172934cde594549a3f46a4e46f417d1bb0ff). The pinned compatibility diff adjusts the CLI context around v1.3.1's `recommend` command. The NVIDIA profile implementation matches the upstream PR blob. The CLI options are opt-in. |
| Thick 3D texture layout | [#4123](https://github.com/larpcity/larp/pull/4123) at [`421adca`](https://github.com/oVolkra/larp/commit/421adca892b741efcffffbd23403d11564093b4c) applies directly. Each depth slab holds its own mip chain, fixing the address mismatch diagnosed by garlique in [#3845](https://github.com/larpcity/larp/issues/3845). The adjacent test patch preserves the earlier CNF check that a partially streamed thick volume uses full backing. |
| Local-shadow denoising | [#3958](https://github.com/larpcity/larp/pull/3958) at `022fc09b` applies first. Four replacements reuse the pre-branch ballot so DXC preserves denoise records. |
| Local-shadow atlas | [#3096](https://github.com/larpcity/larp/pull/3096) at `c45ddd14` follows #3958 as the complete upstream patch. Its seven replacement shaders and two translated writers use the same packed layout. Use the matching executable and shader pack together. |
| Local-shadow tile classification | [#3854](https://github.com/larpcity/larp/pull/3854) at `8a09ea13` supplies its lane-pair classifier rule and regression test through a two-file compatibility patch. |
| Texture flicker troubleshooting | [#2665](https://github.com/larpcity/larp/pull/2665) at `27b2fc3` follows the shadow classifier. The compatibility patch excludes the opt-in switch from warm-manifest identity and retains both DLSS NR exclusions. |
| Screen-space reflection edges | [#4059](https://github.com/larpcity/larp/pull/4059) at `e9603856` applies directly after #2665. Both reflection ray pre-passes use the whole console wave on wave32 hosts. The pinned base already has the reciprocal correction from #3251. No runtime settings change. |
| DirectStorage priority and store recovery | [#4014](https://github.com/larpcity/larp/pull/4014) restores the fourth request-priority class. [#3292](https://github.com/larpcity/larp/pull/3292) drains pending decoded data and stops writes when the disk store cannot open. |
| DirectStorage scheduling | [DILIH `ccc88424`](https://github.com/RicerBoy/DropItLikeItsHot/commit/ccc884247e53dfd8da05744179a3b740f9712802) restores oldest-batch scheduling and targeted wakeups. The compatibility patch retains all four priority classes, #3951's pooled reads, staging and bypass limits, mip cancellation cleanup, and #1984's reuse of the submission buffer. |
| Graphics pipeline lookahead | [#1049](https://github.com/larpcity/larp/pull/1049) at `e3a6c84e` applies directly to the DirectStorage build. The lookahead worker ranks graphics pipelines by first-use wait and prepares previously ranked pipelines in the background on later runs. It remains opt-in. |

The current gameplay candidate tests the #3096 atlas with the #3854 classifier and present settling. The two atlas implementations pack the same shadow fields using different visibility representations. The replay selects the complete #3096 atlas as one unit. The previous linear-atlas candidate remains available for comparison. [Previous checkpoint](https://github.com/fsamareanu/CNF-Larp-Custom/commit/1b65f030746fdef6f6c664134db2c068930e990e)

The approved rollback removes [#4584](https://github.com/larpcity/larp/pull/4584) from the active replay and restores the release's shader lowering file byte for byte. The RR port omits the independent synthetic FP16 translator test that asserted the reverted behavior. The original beta diff, the #4584 archive and the previous checkpoint remain available. RR-specific tests remain in the active suite. [Previous checkpoint](https://github.com/fsamareanu/CNF-Larp-Custom/commit/9ecfb7108644e6f4c757262326148b1c161459a7)

The release's own FOV, weather, screen-effects, recommendation and frame-generation controls remain available. The settings merge retains those defaults and handlers alongside the DLSS controls and both F10 layouts. The sample explicitly disables auto-loading the MFG Unlocker until its existing opt-in is set.

The other previous memory, scheduling, and game-specific ports remain outside the selection. #433 present wait is absent. The pinned release uses its own D3D12 warm-manifest identity. The replacement shader pack is based on the release and includes #3958 and #3096.

## Approved performance integrations

The replay adds the following integrations after the DILIH submission worker. The upstream release pin stays at `3c47b30b`. The sample shows both experimental switches commented out.

| Integration | Pinned change and replay notes |
| --- | --- |
| Direct heap feed | [#1931 at `b634db8c`](https://github.com/larpcity/larp/commit/b634db8c35e550166a3941e74c18f673a9cb80f8). The replay resolves the environment guide context. The GPU upload path stays opt-in. |
| Native FP16 | [#3600 at `cefd5f8d`](https://github.com/larpcity/larp/commit/cefd5f8d662f4186bb54f68892eed51f4e63a277) applies directly. Native 16-bit lowering requires both the opt-in and adapter support. |
| Shader buffer load coalescing | [#1509 at `6bebddbc`](https://github.com/larpcity/larp/commit/6bebddbcf57df14ac07bb4f69dcf5ff523a4abfd) applies directly. Existing bounds and write exclusions apply. |
| Warm-manifest relocation | [#3899 at `7cf9543d`](https://github.com/larpcity/larp/commit/7cf9543d1b4af8ab825ba1c6fe71c3f669933f5f) applies directly. Title, replacement-shader, and driver identity checks remain in place. |
| Constant-table root SRVs | [#3458 at `d8cef2c`](https://github.com/larpcity/larp/commit/d8cef2c15ea141551b86a73998df07d3ecd92011) and the [author's bounds fix](https://github.com/user-attachments/files/36066515/pr-3458-fix.patch). The compatibility diffs preserve `USER_ZERO`, the new direct-constant exports, and the existing ray-query, shader-cache, and pipeline-worker regression fixtures. The bounds fix preserves zero-filled reads beyond the view, including GPU-owned ranges. Its archive SHA-256 is `6CEF36BA10138D3DF853B3833E3A10A42DA7383C7B0B39607AD97C9652A8417F`. |

The active selection excludes #1511, #4297, and the unverified `+0x3de5030` crash guard. The separately posted #3458 descriptor-overflow patch remains pending review.

Attempt `20261210-055713-788` compiled the Windows release in 39.05 seconds without compiler warnings. The independent replay reproduced source tree `0c07b79cdd6baf208a661d4c7cdf6036c795be1f`. The executable SHA-256 is `32DF2CD78DFC9F70FFEBCBD80A4EFBFE0BD0F63BAD64BBCA531C9524545DD5AA`. All 174 replacement shaders and 69 sidecars match the preceding candidate byte for byte. The workspace passed 1,392 tests with 59 ignored, the supplemental D3D12/DXC suite passed all 15 checks, and the real command-list smoke test passed with the DILIH worker off and on. Gameplay performance and image quality on the combined stack remain unmeasured.

## Frame pacing integrations

- [#5104](https://github.com/larpcity/larp/pull/5104) acquires reusable finished allocators directly and moves remaining lease and shadow cleanup out of the small-list lock.
- [#3326](https://github.com/larpcity/larp/pull/3326) splits eligible late submissions into safe groups. The local opt-in extends the planner to detached lists on the DILIH worker, keeps original title-list boundaries and leaves repeated lists or held queue parts on their existing path. It preserves resource sweeping before late submissions.
- [#2581](https://github.com/larpcity/larp/pull/2581) coalesces pre-submission graphics helper lists. The compatibility patches keep direct-feed documentation and leave uploads from the present-copy path immediate.
- [#4856](https://github.com/larpcity/larp/pull/4856) adds Skodar as a separate Streamline frame generator. The port keeps current F9/F10 behavior, preserves the upscaler's numeric choices, and lets Neural Rendering share submitted depth and motion guides before Skodar consumes them.

The sample enables both submission switches and selects Skodar at 2×. See the [runtime guide](Runtime-Configuration.md) for the switches.

Attempt `20261210-070811-130` compiled the Windows release in 37.48 seconds without warnings. A fresh replay reproduced tree `26a1d0ed989c92343d72e7738c2635e07f8c8173`. Executable SHA-256 is `5AA2AE31CB77FC59BDCC2F2DE3BFB094925237EA7AE9E20D20B2D931150A6239`. All 174 shaders and 69 sidecars match the preceding build byte for byte. The workspace passed 1,408 tests with 59 ignored. All 15 supplemental checks and three real-command-list submission smoke runs passed. PowerShell syntax passed. Skodar gameplay, visuals and combined pacing were outside this validation.

## Fork CPU and rendering ports

- [DILIH culling](https://github.com/RicerBoy/DropItLikeItsHot/commit/fb2de76610d77e8deb15999672075bfc7aebd14b) adds an opt-in pass classifier for compute and pixel shaders that build the depth pyramid, reset culling counts or cull objects. These pipelines bypass the wait budget and the explicit pipeline-skip list. Other passes and shader cache identities keep their existing behavior.
- [Bandaid libdeflate](https://github.com/dasidk/bandaid/commit/98502da7d22bd9b5ec21bad0709096b7e096f631), unchanged in the [1.0.7 tag](https://github.com/dasidk/bandaid/releases/tag/1.0.7), adds the upstream wrapper and MIT-licensed libdeflate 1.27 sources. The compatibility patch wires the optional decoder into DirectStorage zlib requests and falls back to the existing decoder when libdeflate cannot decode a request. The pooled reads, scheduler ordering, mip cleanup and staging limits remain in place.
- [Bandaid texture preparation](https://github.com/dasidk/bandaid/blob/efa018bab4da320a0051a82783d78ce48d0bc3f7/crates/larp-gpu/src/mips.rs) optionally creates a texture on the storage completion thread for uploads already prepared. The port runs outside the mip registry lock and preserves the normal submission and cancellation paths.
- CPU overlap verified in this checkpoint includes the sorted copy-run planner, contiguous copy coalescing within each barrier interval and accounting class, and draw-state deduplication for topology, viewport, scissor, blend, stencil, depth bounds and render targets. The NVIDIA USER_ZERO lowering and the previously ported Ray Reconstruction features are present. Copy batching can be compared with the existing LARP_OPT_COPY_BATCH switch.
- The remaining Bandaid differences include deferred guest-list translation and execute help, heap and feed preparation, SMT placement, mesh warmup, audio helpers and libopus. FILLED_LEVELS needs an adaptation that runs in release builds, updates views at safe submission boundaries, and rereads newly available mips without bypassing the existing exposure guards. The empty-texture-heap pressure policy also remains a separate candidate.

The fresh replay reproduced source tree `4d461418afaeea32a2cd28e872de1179d79e61c4`. Release compilation of source commit `0d8f669de19a29e567469c85f81235cd0c7efecb` took 37.932 seconds. All 1411 workspace tests and 15 supplemental checks passed. The workspace suite had 59 ignored tests and emitted an incremental-cache hard-link warning. All 174 replacement shaders and 69 sidecars matched the previous candidate by SHA-256. Executable SHA-256 is `22B82C84F97167C769687B178F6AFACAA9D9213C8BAED28C29295A9EA5D053DB`. Gameplay and performance A/B checks have not been run.

## Release v1.3.1 runtime follow-ups

- [#4585 at b9dc437](https://github.com/larpcity/larp/commit/b9dc4376f5e3f8d9e3f586f640753ef63eac30ad) raises the title alias pool from 2 GiB to 4 GiB minus one 64 KiB page. The enlargement reserves virtual addresses and does not commit the pool's backing pages. The upstream regression checks that the count survives the title's 32-bit size arithmetic and covers the reported 4K Series X Ultra allocation.
- [Windows commit telemetry at e1f99ec](https://github.com/larpcity/larp/commit/e1f99ecea31f40a159d7956c0cff6fda261385af) adds process private commit and Windows system commit/limit to the periodic memory log and adds commit figures to session diagnostics. Pipeline memory checks reuse the same system query.
- Both changes apply as their original patches on the existing pinned base. They add no launcher switches or shader replacements.

The independent replay matched tree `e110950862e8691b5f1efcc48caa7813d3c54ab9`. The locked native release from source commit `e4b01d1c726bcbcbf5cbd783bff417bb4d325841` compiled in 64.744 seconds. The workspace suite passed 1414 tests with 59 ignored, and all 15 supplemental checks passed. The test build reported an incremental-cache hard-link warning and copied the cache files instead. All 174 replacement shaders and 69 sidecars matched the preceding candidate. The executable SHA-256 is `0EC9AA8B84F6FEB0ADE42A8F8039664C08B386373AD7E0837EC409D679A3F300`.

## December 10 upstream audit

Compared the active checkpoint against [GitHub main at `ed812c80`](https://github.com/larpcity/larp/commit/ed812c80c43cfad4b65ccb6db0d3e56f50d4a288), [GTA Hub main at `5bceac4d`](https://git.gtahub.st/gamingwithhomie69/larpcity/commit/5bceac4db60226db3bc81ff7d66b9c48ef2d2ec7), and the [v1.3.1 release branch at `e142346e`](https://github.com/larpcity/larp/commit/e142346ef83965c3fccb651859a118b2a3f15e08). Exact ancestry and stable patch IDs identified these matches.

| Integration | Verified match | Disposition on the current pin |
| --- | --- | --- |
| [#3292](https://github.com/larpcity/larp/pull/3292) | Both mains at [squash `be926498`](https://github.com/larpcity/larp/commit/be926498685e2067f992b5f5db2f07d06fc45ed2). Failed store initialization drains pending decoded data and disables writes. | Keep until rebasing onto a commit with the fix. |
| [#4014](https://github.com/larpcity/larp/pull/4014) | Both mains at [squash `f9d8aeef`](https://github.com/larpcity/larp/commit/f9d8aeef342a809195cc261b1c57cee183646c4f). Four priority classes include real-time. | Keep on this base. On a later rebase, verify all four classes with the DILIH scheduler before requesting retirement. |
| #4585 and Windows commit telemetry | The audited release branch contains [alias pool `b9dc4376`](https://github.com/larpcity/larp/commit/b9dc4376f5e3f8d9e3f586f640753ef63eac30ad) and [logging `e1f99ece`](https://github.com/larpcity/larp/commit/e1f99ecea31f40a159d7956c0cff6fda261385af). | Keep both on the older pinned release commit. |

No exact upstream equivalent was verified in the scanned history for #1012, #1013, #1049, #1509, #1663, #1931, #2581, #2665, #3096, #3142, #3157, #3326, #3452, #3458, #3600, #3854, #3899, #3958, #4059, #4123, #4660, #4856 or #5104. This leaves open the possibility of independent implementations. [#3157](https://github.com/larpcity/larp/pull/3157) has a newer head at `b4efc5552393c778df692ed37b69552d534b5d85`. The active checkpoint keeps its reviewed pin. See the [performance inventory](../configuration/performance-candidates.json) for new candidates and their evidence.

The resolver refactor passed 32 fixtures. Fresh and repeated checkpoint replays reproduced `e110950862e8691b5f1efcc48caa7813d3c54ab9` across 42 patch steps. The locked native release compiled in 98.5 seconds. The workspace passed 1,414 tests with 59 ignored, and all 15 supplemental D3D12/DXC checks passed, including both submission modes.

## Six approved performance and correctness candidates

The checkpoint retains the same upstream pin and appends these changes in order. The compatibility patches stay beside their source archives.

| Change | Replay and scope |
| --- | --- |
| [#4178 `549b0dfc`](https://github.com/larpcity/larp/commit/549b0dfc2fccb95b3f5520853c16c77d468f146c) | Applies directly. Caches published buffer spans, skips unchanged descriptor slots and removes the global `WHOLE` cache lock. |
| [#5145 `3fe1d518`](https://github.com/larpcity/larp/commit/3fe1d518fb04ec29c7967679f766e3a02a74249d) | Applies directly. Clears retired staged descriptors before slot reuse and reads dimensions from the retained resource. |
| [#4477 `25234f6`](https://github.com/larpcity/larp/commit/25234f619aeb0dc76e35c80f1aff8dae2df36505) | All code applies directly. The compatibility patch places its environment row in the older guide. The title hook is build-gated and defaults on for supported waits. |
| [#5122 `cdaa2a7`](https://github.com/larpcity/larp/commit/cdaa2a70332add3f05a44b8e6e2f5f093a271393) | Applies directly after #4178. A GPU-owned writeback advances the reference only for successfully stored bytes. |
| [Frontier `6d88d320`](https://git.gtahub.st/cuddlyblanket/larp-frontier/commit/6d88d320038b989ce3ade5ed041f7d6666108fbd) | Applies directly. Combines the two console mip biases and clamps the result to the host sampler range. |
| [DILIH RC4 `69cf023e`](https://github.com/RicerBoy/DropItLikeItsHot/tree/playtest) | Ports compute barrier narrowing, barrier buffering and the buffer-object upload path. The compatibility patch uses the existing submission window and falls back to staging when relevant copies are pending or GPU submissions are in flight. The existing fed-heap worker and fork defaults remain separate. |

The [runtime configuration audit](Runtime-Configuration.md#compute-barriers-fence-waits-and-direct-object-uploads) records the six launcher switches and their interactions. The replay changes no shader sources. Gameplay pacing, visual quality and the frequency of successful direct object writes still need measurement.

The first combined-switch queue smoke failed on both the preceding build and this candidate with `LARP_SUBMIT_AHEAD=1`. The fixture sampled the producer fence immediately after handing the list to the CPU worker. The compatibility patch now drains the worker before reading the fence. The test still holds the GPU producer behind its gate and checks the cross-queue wait before opening it.

A fresh 48-step replay matched tree `358fa2ad98845c3141818210a6d676d02218288d`. The locked Windows release compiled in 30.27 seconds. The workspace passed 1,430 tests with 60 ignored, and all 15 supplemental D3D12/DXC checks passed. Cargo copied incremental cache files where hard-linking failed. The combined-switch queue smoke passed in both submission modes. The executable SHA-256 is `D208649AE8216FD73C4CE97754318AC2CEF68D2052D0194549D751C7B976885F`. All 174 replacement shaders and 69 sidecars matched the previous build by SHA-256.

## #5119 playtest on the GitHub main replay

The [playtest pins](../configuration/larp-1.3.0-4-pr5119-playtest.json) identify the advisor base and its expected tree. Starting from that exact base, apply the [compatibility diff](../patches/larpcity/larp/compat-PR5119/compat-PR5119-e42fa18.patch). It contains the complete adapted change. It pools eligible staged copies of uploaded buffer objects and preserves the direct GPU-upload path and the committed, zeroed fallback. The [upstream diff](../patches/larpcity/larp/PR5119.patch) preserves the original source. The [release-based checkpoint](../configuration/larp-1.3.0-4-source.json) remains separate.

The paired test profile sets `LARP_OBJECT_DIRECT=0` at startup to exercise the pooled path. On the RTX 4090, the two trial runs logged world-entry maxima of 427.1 and 347.8 ms, compared with 2,362 ms for the advisor baseline with direct uploads enabled and WPR active. The trial varied both the patch and the direct-upload switch. [GitHub #5119](https://github.com/larpcity/larp/pull/5119) · [GTA Hub #5120](https://git.gtahub.st/gamingwithhomie69/larpcity/pulls/5120)

The [mip-buffer follow-up](../patches/standalone/CNF-Larp-Custom/mip-read-buffer-outside-lock.patch) moves allocation and initial zeroing ahead of the mip-state mutex. Handle validation, the pending-read count, and buffer registration still share one critical section. The storage request retains the buffer through completion or cancellation. The follow-up adds no runtime switches. Apply it after the #5119 compatibility diff for this playtest, or independently on the pinned [clean upstream base](https://github.com/larpcity/larp/commit/a6673da4cfe27900374e45e634e4f6033edf83c5). The playtest pins record both resulting trees and the patch checksum.

All three focused read-destination lifecycle tests passed on the private build and on the clean upstream candidate with the follow-up. The browser-closed warm private run recorded eight frames at or above 50 ms and a worst frame of 82.1 ms in the five minutes after world entry. Another warm run of the same build recorded 17 such frames and an 818.5 ms maximum. World entry took 639.4 ms in the browser-closed run. These runs establish successful playback and show pacing variability. The archive contains the lock-scope change alone, and clean upstream gameplay A/B remains pending.

### CLZERO writable-region cache

Apply the [original #4396 patch](../patches/larpcity/larp/PR4396.patch) after the mip-lock follow-up in the GitHub main replay. The [playtest pins](../configuration/larp-1.3.0-4-pr5119-playtest.json) record the GitHub revision, archive checksum and input and output trees. The patch applies directly and keeps each thread's four writable-region entries until eviction. It preserves the decoder's separate next-page readability expiry and introduces no runtime switches or shader changes. Use the GitHub revision for this replay because the GTA Hub mirror carried an older diff when reviewed. [GitHub #4396](https://github.com/larpcity/larp/pull/4396) · [GTA Hub #4397](https://git.gtahub.st/gamingwithhomie69/larpcity/pulls/4397)

The private candidate passed 42 loader tests, including seven Windows protection and reallocation cases, and the pipeline cache-isolation check. With mip reuse and timing enabled in both private builds, queries taking at least 1 ms fell from 925 to zero in the comparable 50-second boat window. World-entry time varied from 438 to 551 ms, and the larger gameplay hitches remained. The archive includes the upstream cache change and its tests. The private mip pool and timing instrumentation remain outside this archive. The archived patch was replayed and its tree verified without compilation.

### Priority mip reserve playtest

The [playtest checkpoint](../configuration/larp-1.3.0-4-priority-mip-reserve-playtest.json) replays the installed candidate from GitHub main `0605797f`. It records the advisor base, the existing #5119, mip-lock and #4396 patches, and the previously local reserve, descriptor, and timing changes. The [refill patch](../patches/standalone/CNF-Larp-Custom/mip-reserve-priority-refill.patch) is the final step. The checkpoint is separate from the default release replay.

```powershell
.\scripts\build\Replay-MinimalSource.ps1 -CheckpointPath configuration/larp-1.3.0-4-priority-mip-reserve-playtest.json
```

The worker fills five 1 MiB buffers and four 2 MiB buffers at startup and services those bins first when refilling. Two 512 KiB slots were traded for one 1 MiB slot. The two 4 MiB buffers and the 24 MiB resident and in-preparation cap are preserved. This is a system RAM reserve for DirectStorage destinations. The 512 KiB class may see more misses under burst load. The refill adds no runtime switches or shader changes. Existing `LARP_MIP_RESERVE_LOGGING_ENABLE=1` reports the request-size counters. The archived `CNF_TITLE_WORKER_TIMING=1` diagnostic is temporary, defaults to off, and registers title wait and semaphore timing only for an opted-in process.

The locked Windows release built successfully. All six targeted mip reserve tests passed, including startup refill, budget accounting, and zero-fill before reuse. The optional worker timing changes passed 11 targeted wait tests in the preceding candidate. Full workspace and D3D12/DXC regression suites and the refill gameplay comparison are pending.

### 256 KiB mip reserve playtest

The [256 KiB playtest checkpoint](../configuration/larp-1.3.0-4-mip-reserve-256kib-playtest.json) extends the priority-refill checkpoint with two patches. The [25 MiB patch](../patches/standalone/CNF-Larp-Custom/mip-reserve-indirect-timing.patch) restores four 512 KiB slots while retaining five 1 MiB slots. It also adds opt-in timing for indirect recording and `ExecuteCommandLists` through `CNF_INDIRECT_TIMING=1`. The [26 MiB patch](../patches/standalone/CNF-Larp-Custom/mip-reserve-256kib-slots.patch) increases the 256 KiB class from four to eight slots and raises the shared budget for classes below 4 MiB from 17 to 18 MiB. The 4 MiB class keeps its separate 8 MiB budget. The 26 MiB change adds no runtime switches, shader changes, or cache-key changes. The changed executable identity requires a fresh warm manifest on first use.

```powershell
.\scripts\build\Replay-MinimalSource.ps1 -CheckpointPath configuration/larp-1.3.0-4-mip-reserve-256kib-playtest.json
```

The checkpoint replay matched source tree `030abaeae9a9ccdad03081d83ca7e96db3332290`. The locked Windows release built successfully and all six mip-reserve unit tests passed. The full workspace and D3D12/DXC suites remain pending. This checkpoint is optional and the default release replay still uses its existing selection.

## Reproduce the source

Run from the CNF repository root. Git fetches only the pinned upstream commit. The script checks the SHA-256 of every compatibility patch and the Git tree after each application, then verifies an existing replay on subsequent runs.

```powershell
.\scripts\build\Replay-MinimalSource.ps1
```

The default checkout is `build/source-1.3.0-4-v131-runtime-refresh-replay`. To use another empty location, pass `-SourceRoot`. To replay another schema 1 checkpoint, pass `-CheckpointPath configuration/<file>.json`. Its branch, HTTPS upstream remote, ref, pinned commit, ordered patches and expected trees come from that checkpoint. The replay is recorded in the consolidated build log. Use the [Windows build prerequisites](Build-and-Deployment.md#requirements) before compiling this checkout:

```powershell
Push-Location .\build\source-1.3.0-4-v131-runtime-refresh-replay
try {
    cargo test --locked --workspace --target x86_64-pc-windows-msvc
    if ($LASTEXITCODE -ne 0) { throw 'Workspace tests failed.' }
    cargo rustc --locked --release --no-default-features `
        --config profile.release.opt-level=3 --config profile.release.debug=0 `
        --config profile.release.debug-assertions=false --config profile.release.strip=true `
        -p larp --bin larp --target x86_64-pc-windows-msvc -- -C link-arg=/DEBUG:NONE
    if ($LASTEXITCODE -ne 0) { throw 'Release compilation failed.' }
} finally {
    Pop-Location
}
```

## Validation

### Optional DILIH submit-ahead worker

The [DILIH 1.3 playtest source](https://github.com/RicerBoy/DropItLikeItsHot/commit/72202dc38e2975e9b0fc1be72680c94d89a34af5) introduced the submission worker in a larger snapshot. The source archive is the unedited Git diff for its worker, queue, fence and module registration files. The adjacent compatibility patch takes the worker and queue ordering into this branch's late-submission path. It leaves DILIH's view-pass changes, submission merge and auto-exposure changes out.

The existing mode stays the default. Enable the worker with `LARP_SUBMIT_AHEAD=1` at startup. A queue submit detaches the host command lists before the title can reset them. CPU worker drains precede present, blocking fence waits, final queue release and suspend. The existing GPU settle behavior remains in place. Set `LARP_SUBMIT_AHEAD_LOGGING_ENABLE=1` to report completed requests and host command lists at most once per minute. This is a local diagnostic for the DILIH playtest commit. The default skips list counting and time sampling. The warm manifest ignores this logging switch.

Build attempt "20261210-005935-836" compiled in 34.805 seconds. A fresh replay reproduced tree "60e5b787674400d1ecdf9d9158da9a9fbb1480b4". The executable SHA-256 is "B6EF04D55F2CEE1E7E3CF1DF1D7FFCBD0F4C80653AC58DCA859699BEAA9F4934". All 174 shaders and 69 sidecars match the previous candidate. Both CLI smoke checks passed.

The focused queue and fence tests passed (17 unit tests). The D3D12 smoke test on the RTX 4090 passed in two isolated processes with the worker off and on. With the worker on, a genuine command list reached the named worker and the ordered fence values were observed. With the worker off, the worker processed zero submissions and the same fence values were observed. The smoke test uses a pre-signalled queue wait. Full regression and gameplay checks remain pending.

### Opt-in submission activity logging

Attempt `20261210-065210-286` compiled the Windows release in 72.10 seconds without warnings. An independent replay reproduced tree `6a6c1d8896a216c87c4a1ef9daa1cf3515754468`. The executable SHA-256 is `BD1ECA7D109C76D03706529F38E82ED0C3ABDE6F5AC8EEE7862030A41426E11B`. The build verified 174 replacement shaders and 69 sidecars.

All 1,393 workspace tests and 15 supplemental D3D12/DXC checks passed, with 59 workspace tests ignored by default. The new test covers the minute boundary and counter reset. The real-command-list and ordered-fence test passed with the worker off and with the worker on under both logging settings. Gameplay benchmarking remains pending.

### Ultra Quality rollback

The tested #4517 head returned NGX `0xbad00010 (UnsupportedParameter)` on the 0.77 render-scale switch with plain DLSS, FG off, and NR off. The upscaled output was unwritten and subtitles remained visible. The selected stack now keeps that render scale and sends the previous NGX Quality value (2). Native still sends DLAA (5), and the `Auto` and NGX Default choices, RR fallback control and #1663 remain. The original #4517 files and the previous port stay archived. The candidate inventory records when to recheck upstream. [#4517](https://github.com/larpcity/larp/pull/4517)

Attempt `20261210-001439-644` compiled in 43.73 seconds without compiler warnings. The fresh replay reproduced tree `408964bb4affa07939d8cecaa45210da233907e5`. Eight focused DLSS unit tests and both CLI smoke checks passed. The executable SHA-256 is `71FF46C49A9D490B87B2223212B5216EB692D2A5F2BA77B0337CE6D03DBA372B`. All 174 replacement shaders and 69 sidecars matched the preceding candidate. The full regression suite and gameplay retest are pending.

### Earlier DLSS SR preset and Ultra Quality candidate

The source retains #1663. The Native smearing was gone in the user's retest of the #1663 build. The three subsequent ports keep the same v1.3.1 base.

- #4517 at 6828c917 maps scales 0.72 through below 0.98 to NGX Ultra Quality for Super Resolution. The port preserves the existing DLSSD mapping for Ray Reconstruction.
- #3142 at 1ea3a7b9 adds opt-in per-mode preset hints and keeps preset changes out of warm-manifest identity.
- #3452 at 74eb98b4 exposes Auto and NGX Default through the existing live F10 Super Resolution preset control, including the fallback control under Ray Reconstruction. The launcher override retains the existing precedence. Ultra Performance uses L from #3142.

The original PR diffs are archived verbatim. Three adjacent compatibility patches carry the source changes against the retained CNF stack. No replacement shader sources changed. The fresh replay reproduced the compiled tree. Attempt 20261210-000116-510 built in 66.933 seconds without compiler warnings. The executable SHA-256 is 7EE5C5185255CA66F5C5AB62213534FC5BFC55662E866B6EAF196F682C5CC189. CLI smoke checks and all 174 replacement shaders and 69 sidecars verified. The following gameplay check confirmed the live F10 preset changes in Quality and reproduced the Ultra Quality black screen documented above.

### #1663 Native 4K FinalGather candidate

[#1663](https://github.com/larpcity/larp/pull/1663) at d1cff9c4 applies directly on the restored pre-trial source. It splits large one-dimensional FinalGather dispatches while preserving logical group offsets and uses a GPU-counted indirect signature or individual commands as a fallback. The patch adds no runtime switch and changes no replacement shader files.

Attempt 20261209-235406-982 compiled source fb8927410ecda5c18294e724654daf3375da00bb in 45.45 seconds. The independent replay reproduced tree 97a88b917d82760882d5e7228685bd6fdc32ec80. Local deployment verified the installed executable, shader pack, and rollback backup. The executable SHA-256 is BC9D4DC1BFF48622CE4889C98D821B5FA73B5F78B4C5C099A2BE6D6065A728FA. The 174 replacement shaders and 69 sidecars match the preceding candidate. PowerShell syntax and the CLI checks passed. Regression suites remain deferred and the effect on the target scene awaits gameplay verification.

### Rollback of the plain-DLSS shimmer trial

The active replay again ends at the #1049 source tree cce9a11e057bbc3687165198b49de81c6c23bc97. The three trial ports are inactive. #3690 did not resolve the Native artifact at 3840×2160, the opt-in #1558 mask did not bind in the captured gameplay, and the plain-DLSS input guards logged zero corrections. The historical patches and checksums remain available.

The local rollback restored source 5029032e730d21c582d9e976d55019d44cdcd63a and verified executable SHA-256 4702F363BE122300E01B8EEDAAEB1309F32A95875EA1A8B0E8AD59B0CBF1DFF8, 174 replacement shaders, and 69 sidecars against the existing candidate receipt. The outgoing trial runtime and settings were backed up. The installed launcher and the title settings were restored to the pre-trial profile without restarting the game.

### #3690 Native DLSS dimensions candidate

[#3690](https://github.com/larpcity/larp/pull/3690) at cff40d25 applied directly. Plain DLSS Native uses the exact output dimensions. Scaled DLSS, Ray Reconstruction and the other upscalers retain the existing grid calculation. The patch adds no runtime control or replacement shader changes. At 3840×2160 the dimensions already fit the grid, so the reported Native corruption remains a gameplay question.

Attempt 20261209-233113-870 compiled source 8d58a827c51dc29a5ada220b53c11f40af46f099 in 65.79 seconds. The independent replay reproduced tree cd8a28e0eae085e6efd04f7b7aa589aa9ca608d1. The local deployment verified executable SHA-256 4FFD7E54F6D0E7F858CF7244CFD1EFCEF64C8D621F99CC05FA17ABE4FABA3CC9, 174 replacement shaders, 69 sidecars, and the rollback backup. The shader pack matched the previous candidate byte for byte. PowerShell syntax and the CLI checks passed. Tests were skipped for this gameplay trial.

### Plain DLSS input guards and reactive-mask candidate

Attempt `20261209-225614-650` compiled source `fab3b231f5b701078a90b7cb5d7028add3b2263c` in 48.85 seconds. The independent replay reproduced tree `a4bd71ade336be57a61ea165509f783c74441861`. Deployment verified the executable SHA-256 `E184523B557C3B2E9C8DD1F900F560A36F0F309A30EE5E0AF17538E790FDEF48`, all 174 replacement shaders and 69 sidecars, and the rollback backup. The shader pack matches the preceding candidate. PowerShell syntax and the executable CLI entry points passed. Regression suites were deferred to the end of the tuning series. Gameplay verification is pending.

The [DILIH input guards](https://github.com/RicerBoy/DropItLikeItsHot/commit/f867ab9d316eac4f80a9da5206a57c7ab1545361) log the first eight corrected plain-DLSS dispatches and subsequent power-of-two totals. [#1558](https://github.com/larpcity/larp/pull/1558) contributes its opt-in plain-DLSS reactive-mask path. The RR evaluation and Streamline code retain their existing behavior. The pinned v1.3.1 base already supplies the [#3838 bumper-flicker fix](https://github.com/larpcity/larp/issues/3838) through the default title-camera and camera-history path.

### #1049 graphics pipeline lookahead candidate

Attempt `20261209-221947-554` compiled source `5029032e730d21c582d9e976d55019d44cdcd63a` in 91.18 seconds. The independent pinned replay reproduced tree `cce9a11e057bbc3687165198b49de81c6c23bc97`. The executable SHA-256 is `4702F363BE122300E01B8EEDAAEB1309F32A95875EA1A8B0E8AD59B0CBF1DFF8`. All 174 replacement shaders and 69 sidecars match the DirectStorage candidate.

The workspace suite passed 1,352 tests with 54 ignored, including the lookahead activation, residency and commit-headroom regressions. All 15 supplemental D3D12 and DXC checks passed. Deployment verified the runtime, shader pack and rollback backup. The local comparison enables lookahead and disables drawn-pipeline retention in the launcher. Gameplay and first-use frame times remain to be measured.

### DirectStorage scheduler candidate

Attempt `20261209-221437-330` compiled source `7c8da30425f1390c184e19b9a86ad4ece5a79fd9` in 70.06 seconds. The independent replay reproduced tree `5e676e85cf7789fe3cbd76e4a2770fe980983ec4`. The installed executable SHA-256 is `FD03C09B4E951F3A52187BB987EE1D55C700FABE420026AC1604953191AE9430`. All 174 replacement shaders and 69 sidecars match the preceding #4059 candidate byte for byte. The runtime swap verified the installed and previous artifacts and preserved the launcher and settings. Gameplay performance remains to be measured.

The targeted DirectStorage suite passed 32 tests with 3 ignored under each of `oldest` with `one` wakeups and `fair` with `all` wakeups. This covers the real-time priority class, staging and bypass limits, concurrent submissions, overlapping destinations after cancellation, archive-handle fallback, and failed store startup cleanup. The Windows workspace suite passed 1,339 tests with 54 ignored. All 15 supplemental D3D12 and DXC checks passed.

### #4059 screen-space reflection candidate

Attempt `20261209-213448-284` compiled source `d4bf89b781a8a4c2fe18eb93ba2f1679745b145a` in 56.62 seconds. The independent pinned replay reproduced tree `371a4d6aeaa862fe3ea12e594ec8a15b53f85d9a`. The executable SHA-256 is `DEFD3EEEBE8BE77E3ADC48C5E360EA9B4B46DA07ACABD5E25BB6570F9C0B921B`. The 174 replacement shader files and 69 sidecars matched the previous gameplay candidate byte for byte. The two changed reflection shaders are translated at runtime.

The Windows workspace suite passed 1,330 tests with 54 ignored, including the new wave-wide pre-pass regression among the passes. All 15 supplemental D3D12 and DXC checks passed, covering both submission modes. The candidate remains staged locally for visual verification.

### #3958, #3096, #3854 classifier and #2665 gameplay candidate

Attempt `20261209-211209-073` compiled source `05256b3f0766892dc34864cf3f99da0d723de963` in 90.84 seconds. The independent pinned replay reproduced tree `d2e342e0fb712869f71e1e5eeec85ff9449295a4`. The executable SHA-256 is `A22FE9DB711A84457284FEDC725B0B398F16129D79DC3AD3D1E1B4257F22AA3B`. All 174 DXIL files and 69 sidecars passed deployment and rollback verification. The DXIL files match the earlier #3096 candidate byte for byte, and the sidecars match after line-ending normalization.

The runtime swap preserved the launcher and its existing present-settling opt-in. Regression suites and offline precompile were skipped for this gameplay candidate. Visual verification is pending.

### #2665 checkpoint

Attempt `20261209-204552-985` compiled source `393d91b2669d61811750ad611c2ab515cc7e74a4` in 86.88 seconds. The independent pinned replay reproduced tree `dfc69d672b5b7272ddf6300353383a9ceefb2587`. The executable SHA-256 is `AA60DD4B423567732B1605806A3D159FA33AFA37FEA34F040983F25EAD524C39`. All 174 DXIL files and 69 sidecars matched the preceding #3854 and #3958 build byte for byte.

The Windows workspace suite passed 1,329 tests with 54 ignored. All 15 supplemental D3D12 and DXC checks passed, including both submission modes. The warm-manifest regression confirmed reuse with the switch set to either `0` or `1`. The local deployment verified the executable, shader pack, and rollback backup. Gameplay comparison remains pending.

### #3854 and #3958 checkpoint

Attempt `20261209-203709-239` compiled source tree `477a836fd96d399776a9e806e5b3f8e6e8dd36e5` in 81.48 seconds. An independent pinned replay reproduced that tree. The executable SHA-256 is `372F8137B8228A2B04ADF735B9B45894FB86AAF8B016694572426BA4C7D02323`. All 174 DXIL files and 69 sidecars were checksum-verified. Relative to the #3854-only build, #3958 changes four replacement shaders and their four wide-heap variants. The shader crate passed 113 tests with 4 ignored. The full workspace suite and gameplay were outside this check.

### #3854 checkpoint

Attempt `20261209-202050-441` compiled the Windows release in 60.38 seconds. The pinned replay reproduced tree `040366032072e0dd47b0df9186e12eb9a3603189`. The executable SHA-256 is `864D7921E4390689E95B97136402EF8D908A80D1C0841C5ADB15E502A42D5ABD`. All 174 DXIL files and 69 sidecars were checksum-verified. The shader crate passed 113 tests with 4 ignored, including the classifier and atlas regressions. Gameplay and the full workspace suite were outside this candidate check.

### #3096 checkpoint

Attempt `20261209-200602-301` compiled the Windows release in 77.44 seconds. The pinned replay independently reproduced tree `595d853765da1ac7c358cd6bbf9db0c167ed1fc2`. The executable SHA-256 is `7A443AD5886BA69880E9F79B2E19068374A0485FAA9512F7AFAA555A8A036E8C`. The compiled pack includes the seven affected replacements and their wide-heap variants. All 174 DXIL files and 69 sidecars were checksum-verified. This fast candidate skipped the regression suites. The later gameplay retest still showed the rectangular patches in the cooler.

### #3958 checkpoint

Attempt `20261209-195549-827` compiled the Windows release in 58.84 seconds. The pinned replay independently reproduced tree `19b028ecd38119258064e43161977799cf652793`. The executable SHA-256 is `AD7634549C5FF7252D426E774AD41538B4D2166E52F5EE1621299FBECB57BCA2`. The four changed DXIL files were verified and combined with the previous verified shader pack. Their interfaces are unchanged. The regression suites were skipped for this fast candidate. Scene-specific visual verification is pending.

### #4123 checkpoint

The checkpoint with #4123 reproduced tree `e63b2c24fbc975604702a476e387b2dd74e1042c` on the same v1.3.1 base. The upstream diff changes texture address calculations. The local patch adds only the streaming regression. No launcher or profile switches are required.

Attempt `20261209-194226-091` compiled the Windows release in 61.935 seconds. The executable SHA-256 is `ADD86FA05299A5D058A5992757250EB53FA4B775ED730102AB71BD4A481F991E`. The already-installed 174 replacement shaders and 69 sidecars matched the inventory and were reused for gameplay. All seven focused texture layout and streaming tests passed in attempt `20261209-194909-591`. The full workspace and supplemental suites were skipped at the user's request.

The isolated Series X smoke test reused the warmed cache with DLSS Quality, HDR10 on, and frame generation and Neural Rendering off. Startup warmup reported zero shader-cache misses and zero pipelines created without a cached blob. The longest frame in the interview-to-boat capture window was 579 ms, with a 2.14-second stall earlier in the opening load. The log contained no water-volumetric pipeline errors. The installed executable and settings matched their pre-test checksums.

The hard cloud band visible in the earlier boat close-up was absent in the same shot. The earlier capture used DLSS Ultra Quality. The shoreline and water surface appeared continuous in the sampled shots. Bright areas in the sky, water and boat still looked washed out in the desktop captures. HDR capture conversion and in-game exposure remain to be distinguished. The original nighttime cloud view and temporal ghosting were outside this check.

### #4660 checkpoint

The checkpoint with #4660 reproduced tree `6087c86a65907383ad0281994bdfad6bdd4122a5` on the same v1.3.1 base. Only `apps/larp/src/main.rs` and `apps/larp/src/nvprofile.rs` differ from the previous validated tree. Shader replacements and cache identities are unchanged by this integration.

Attempt `20261209-192823-960` compiled the Windows release in 58.985 seconds and verified `nv-profile --help` and `recommend --help`. The executable SHA-256 is `EA5F2F048133ED6B22E19FEBF36BA65F078E88D3B897426966F91D9211B25C72`. The installed copy of each of the 174 replacement shaders and 69 sidecars matched the build inventory. The focused RR fixture passed before the larger regression run was canceled at the user's request. The workspace and supplemental suites were skipped for this build.

The Series X smoke test used existing replacement shaders and a previously warmed cache with DLSS Quality and frame generation off. It reached the boat scene and logged zero shader-cache misses and zero pipeline creations without a blob during startup warmup. The logs recorded a 2.45-second opening-load stall and a 629 ms maximum between the end of the interview and the boat. The run used the existing 2048 MiB NVIDIA profile with the driver-default DXCache directory and cap. The executable, launcher and settings of the main installation matched their pre-test checksums.

### Previous checkpoint

Attempt 20261209-163918-856 built source `370670d0215f20cc60eeb04fccd1489be940fff2` and tree `4fd53751dfcadfee417c22395ad51dc4fd99680b`. A fresh checkout and a repeat check reproduced the tested tree. The full Windows x64 workspace suite reported 1,311 passed, zero failed, and 54 ignored. The RR spatial bypass and both F10 layout regressions passed. All 14 distinct supplemental D3D12/DXC checks passed. The suite also repeated its queue check with the historical async override disabled.

The release compiled in 43.029 seconds with no release warnings. The post-processed executable is 19,075,584 bytes with SHA-256 `6E8F9D20490175B1C4A79F25D291509CF267FDCC2697A6457F74F5C31617D71B`. All 174 compiled shader replacements and 69 sidecars were checksum-verified. In-game rendering and performance remain unverified.
