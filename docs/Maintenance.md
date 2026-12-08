# LARP custom migration

Upstream: https://github.com/larpcity/larp  
Custom repository: https://github.com/fsamareanu/CNF-Larp-Custom  
Selected fork: https://github.com/RicerBoy/DropItLikeItsHot

This directory contains the active updater, selected patch archives and adapted source ports. The fresh-build audit covers the selected upstream PRs, fork items and approved standalone ports. The reviewed audit determines which items need to be applied. Historical 38-item attempts retain their original inputs.

The six [DropItLikeItsHot 1.2.3 groups](DILIH-v1.2.3.md) are applied after the previously selected stack and retain separate source commits. The review records provenance, parity decisions, source evidence and the proposed regression and gameplay comparisons.

## Pinned performance ports

On `codex/performance-audit-20261209`, use `-Resume -PinnedPerformancePorts -PatchOnly` with the existing pinned checkout, then `-Resume -PinnedPerformancePorts -BuildOnly -RunTests -ExpectedSourceTree <tree>` on the same checkout. The updater verifies attempt `20261208-211921-530`, upstream `4cca837568d80d2fc18f9d56168821ad0c1f9eed` and the reconstructed tree before applying the ports to exact source commit `e015f4d728dcfd2949ca5e8dca3d04f02a703b31`. The snapshot records the ordered pins from [the port configuration](../configuration/pinned-performance-ports.json). Recovery of the baseline and incoming Git objects can use `backups/pinned-performance-4cca8375.bundle` alongside the existing frozen input backup.

1. [LARP-AMD atomic VRAM reservation](https://github.com/iceboerg00/larp-amd/commit/b53f699e00b9fe15c2f90522a6b7359d0f9950d2) applies directly and preserves the current VRAM threshold.
2. [#4011 legacy barrier resource ownership](https://github.com/larpcity/larp/pull/4011) applies directly and retains host textures and depth twins on the command list.
3. [#3958 local-shadow ballot](https://github.com/larpcity/larp/pull/3958) applies directly to the four #3096 replacement shaders. Artifact validation requires each shader to compile.
4. [#4014 DirectStorage priority](https://github.com/larpcity/larp/pull/4014) uses its separate compatibility patch to preserve DILIH's `oldest` and `fair` policies, wake settings and staging boundaries alongside #3951. Regressions cover the real-time class under both ordering policies.

These four changes add no runtime switches and keep the existing sample settings. TrinityForever15 #1 stays deferred.

## Integration classifications

- **Direct merge / direct cherry-pick (unmodified integration):** no manual edits or conflict resolver was required in the latest validated run. Git can still combine surrounding upstream changes; this does not certify byte-for-byte identity of every final file or patch ID.
- **Adapted merge / adapted port:** custom conflict resolution or source/API adjustments are used to retain the selected functionality alongside other changes.
- **Partial:** only an identified subset is imported, or functionality already present upstream is reused instead of importing duplicate code. Omitted portions are listed explicitly.
- The classifications below reflect the 38-item pinned PatchOnly replay on upstream `018661f509a2e36ab9c48fa058a5b6f511e5bbcd`. Future heads may require different resolutions.

## 1. Upstream LARP pull requests (merge order)

Fresh rebuilds fetch all selected upstream PR heads. The appended PRs are listed in the performance batch. Archive links identify reference diffs.

| Order | PR / archive | Purpose | Classification | Integration details |
| ---: | --- | --- | --- | --- |
| 1 | [#1074](https://github.com/larpcity/larp/pull/1074) / [patch](../patches/larpcity/larp/PR1074.patch) | Pipeline wait budget / multi-drop | Adapted merge | Preserves upstream quad-mask fallback and opt-in repeated drops; known conflict resolver. |
| 2 | [#1419](https://github.com/larpcity/larp/pull/1419) / [patch](../patches/larpcity/larp/PR1419.patch) | Descriptor read changes | Direct merge | No manual resolution in latest successful patch-only run. |
| 3 | [#1161](https://github.com/larpcity/larp/pull/1161) / [patch](../patches/larpcity/larp/PR1161.patch) | Host submission changes | Direct merge | No manual resolution. |
| 4 | [#1558](https://github.com/larpcity/larp/pull/1558) / [patch](../patches/larpcity/larp/PR1558.patch) | Streamline frame generation / DLSS integration | Adapted merge | Combines upstream GPU timing with incoming DLSS/Streamline behavior. |
| 5 | [#1049](https://github.com/larpcity/larp/pull/1049) / [patch](../patches/larpcity/larp/PR1049.patch) | Speculative pipeline lookahead | Adapted merge | Preserves speculative lookahead and guarded world-load residency. |
| 6 | [#666](https://github.com/larpcity/larp/pull/666) / [patch](../patches/larpcity/larp/PR666.patch) | BCPack strip decoder | Direct merge | Latest head merged cleanly; older guarded resolver exists. |
| 7 | [#996](https://github.com/larpcity/larp/pull/996) / [patch](../patches/larpcity/larp/PR996.patch) | Pipeline/runtime and thread-priority changes | Direct merge | No manual resolution. |
| 8 | [#1534](https://github.com/larpcity/larp/pull/1534) / [patch](../patches/larpcity/larp/PR1534.patch) | Retained RAM / scratch-buffer caps | Adapted merge | Resolves cardzones conflict; retains bounded texture scratch (2 MiB) when later texture port is applied. |
| 9 | [#1403](https://github.com/larpcity/larp/pull/1403) / [patch](../patches/larpcity/larp/PR1403.patch) | Staging memory management | Direct merge | No manual resolution. |
| 10 | [#1450](https://github.com/larpcity/larp/pull/1450) / [patch](../patches/larpcity/larp/PR1450.patch) | GPU residency management | Direct merge | No manual resolution. |
| 11 | [#1413](https://github.com/larpcity/larp/pull/1413) / [patch](../patches/larpcity/larp/PR1413.patch) | Nonblocking pipeline blob writer / warmup | Adapted merge | Preserves 64 MiB gameplay writer budget, lookahead retries, quad residency and telemetry. |
| 12 | [#1313](https://github.com/larpcity/larp/pull/1313) / [patch](../patches/larpcity/larp/PR1313.patch) | Pipeline creation retry tracking | Direct merge | No manual resolution. |
| 13 | [#1108](https://github.com/larpcity/larp/pull/1108) / [patch](../patches/larpcity/larp/PR1108.patch) | Shader translation pack | Adapted merge | Retains both pack and upstream sampler modules, plus existing prefetch shutdown. The resolver verifies both declarations were independently added with `pub(crate)` visibility. |
| 14 | [#1955](https://github.com/larpcity/larp/pull/1955) / [patch](../patches/larpcity/larp/PR1955.patch) | Audio pools / denormal handling | Approved, pending validation | Replaces #763 and #1143; historical #763 port retained only for pinned replay. |
| 15 | [#1552](https://github.com/larpcity/larp/pull/1552) / [patch](../patches/larpcity/larp/PR1552.patch) | Pipeline wait telemetry | Direct merge | Pinned head merged automatically. The guarded resolver remains available for reviewed conflict shapes. |
| 16 | [#1308](https://github.com/larpcity/larp/pull/1308) / [patch](../patches/larpcity/larp/PR1308.patch) | Bundled launcher scripts | Direct merge | No manual resolution; user's launch.ps1 not changed. |
| 17 | [#1012](https://github.com/larpcity/larp/pull/1012) / [patch](../patches/larpcity/larp/PR1012.patch) | Medium performance overlay | Direct merge | No manual resolution. |
| 18 | [#1013](https://github.com/larpcity/larp/pull/1013) / [patch](../patches/larpcity/larp/PR1013.patch) | Large performance overlay | Direct merge | Stacked on #1012; archive overlaps #1012, do not apply twice. |
| 19 | [#432](https://github.com/larpcity/larp/pull/432) / [patch](../patches/larpcity/larp/PR432.patch) | Tiled shadow shader translation | Direct merge | Latest head merged cleanly; older guarded resolver exists. |
| 20 | [#521](https://github.com/larpcity/larp/pull/521) / [patch](../patches/larpcity/larp/PR521.patch) | Replacement compute shaders | Direct merge | No manual resolution. |

## 2. DropItLikeItsHot changes (application order)

These are applied after upstream PR #521. Standalone commit SHAs are origin/provenance identifiers. Fork PRs are fetched live, and a changed head stops the build until the reviewed port is refreshed. The original six fork items and PR #205 passed patch-only validation; the four newest entries subsequently passed PatchOnly; compilation remains pending.

| Order | Source / archive | Purpose | Classification | Included / adapted / omitted |
| ---: | --- | --- | --- | --- |
| 21 | [5e7292b](https://github.com/RicerBoy/DropItLikeItsHot/commit/5e7292bb73a159731933d811bf557787719bd534) / [patch](../patches/standalone/RicerBoy/DropItLikeItsHot/5e7292bb73a159731933d811bf557787719bd534.patch) | DLSS Ray Reconstruction | Adapted port | Local RR patch (not raw upstream diff); applies after 20 PRs. Integrates settings, NGX RR, G-buffer, decode, drawing and reporting. Not a byte-identical cherry-pick. |
| 22 | [2ef9123](https://github.com/RicerBoy/DropItLikeItsHot/commit/2ef9123256876f48dc2d0bf76b8aef533f15b67f) / [patch](../patches/standalone/RicerBoy/DropItLikeItsHot/2ef9123256876f48dc2d0bf76b8aef533f15b67f.patch) | Cancel queued uploads for released pieces | Direct cherry-pick | Entire commit selected; clean cherry-pick in latest validated run. |
| 23 | [6956496](https://github.com/RicerBoy/DropItLikeItsHot/commit/69564964ecc5dc3d030cfc547d02fa0506456e5f) / [patch](../patches/standalone/RicerBoy/DropItLikeItsHot/69564964ecc5dc3d030cfc547d02fa0506456e5f.patch) | Split oversized indirect dispatches into four | Direct cherry-pick | Entire commit selected; automatic Git merge of indirect.rs, no manual edits. |
| 24 | [451cf6b](https://github.com/RicerBoy/DropItLikeItsHot/commit/451cf6b7ef8cad7be1a026e88c8ed33b0b8ff20f) / [patch](../patches/standalone/RicerBoy/DropItLikeItsHot/451cf6b7ef8cad7be1a026e88c8ed33b0b8ff20f.patch) | HDR paper white, display detection and metadata | Adapted / partial (documentation) | Retains incoming HDR source code; deliberately excludes fork README, CHANGELOG and CREDITS modifications to preserve LARP documentation layout. Attribution retained through cherry-pick. |
| 25 | [dae497b](https://github.com/RicerBoy/DropItLikeItsHot/commit/dae497b13d5ff054c4841e0941eb4e80e16d3aec) / [patch](../patches/standalone/RicerBoy/DropItLikeItsHot/dae497b13d5ff054c4841e0941eb4e80e16d3aec.patch) | Filled texture levels and critical culling waits | Adapted port | Six selected GPU source paths; replaces overlapping with_runs hunk to retain #1534 cap; identifies culling shaders using existing containers and bypasses budget for critical chains. Fork-only documentation/integration details not imported wholesale. |
| 26 | [f0fcc23](https://github.com/RicerBoy/DropItLikeItsHot/commit/f0fcc23866c091b89c2273b7b5a88497009fa0bf) / [patch](../patches/standalone/RicerBoy/DropItLikeItsHot/f0fcc23866c091b89c2273b7b5a88497009fa0bf.patch) | Offline shader/pipeline precompile | Adapted port | Uses the current catalog buffer, shared graphics states and gameplay cache keys. An incomplete catalog cannot produce a completion marker. Synchronous offline blob writes preserve the nonblocking gameplay writer. |
| 27 | [#205](https://github.com/RicerBoy/DropItLikeItsHot/pull/205) / [patch](../patches/RicerBoy/DropItLikeItsHot/PR205.patch) | HDR overlay PQ/sRGB cache | Adapted port | Three functional hunks retained; regression test moved to file scope and Picture initialized with rgba: None for #1012/#1013 compatibility. |
| 28 | [c1b903f](https://github.com/RicerBoy/DropItLikeItsHot/commit/c1b903f36dedec2bd14ef5f8d8454bbbc4148a52) / [patch](../patches/standalone/RicerBoy/DropItLikeItsHot/c1b903f36dedec2bd14ef5f8d8454bbbc4148a52.patch) | HDR10 PQ across FG and planes | Adapted port | All five source-file diffs retained with context adjusted for upstream 6x FG limit (MOST_GENERATED=5); includes DLSS-FG, FSR-FG, MVFG and premultiplied HUD correction/tests. |
| 29 | [#197](https://github.com/RicerBoy/DropItLikeItsHot/pull/197) / [patch](../patches/RicerBoy/DropItLikeItsHot/PR197.patch) | Placed-view normalization | Partial / upstream overlap | Only exposes existing normalize_placed_desc and normalizes resource/description at direct mips::view entry. Existing upstream device SRV/UAV and shape-key normalization retained. Does not import the fork's full without_padding function, changed dimension policy, console-tail policy or its new tests. |
| 30 | [#108](https://github.com/RicerBoy/DropItLikeItsHot/pull/108) / [patch](../patches/RicerBoy/DropItLikeItsHot/PR108.patch) | Color pass over depth protection | Adapted / partial (launcher) | Ports over_depth classification and its regression test; uses LARP's lasting path for base pipelines with LARP_COLOUR_FIRST=1 (off by default). Keeps quad fallback, multi-drop and culling policies. Does not import Victory screen-worker scheduling or Scarlet launcher switch. |
| 31 | [9621280](https://github.com/RicerBoy/DropItLikeItsHot/commit/96212805248c2b83531fc4c0b1dab54c24e73082) / [patch](../patches/standalone/RicerBoy/DropItLikeItsHot/96212805248c2b83531fc4c0b1dab54c24e73082.patch) | Refused compute pipeline reliability | Partial adapted port | Includes fixed-wave conservative translation/cache key, retry with binding compatibility check, refusal test switch, indirect guard after permanent refusal, min-wave detection and relevant tests. Excludes fork CLI --conservative, standalone hostcaps module/report, DRED next-start marker, cache_dir helper and fork docs. Existing 4-way indirect split retained. |

### Fork integration policy

For historical attempts, apply the original RicerBoy Ray Reconstruction port before the five fork commits. For enhanced attempts, apply Rickestrickster Ray Reconstruction once after the complete selected stack. Keep these five fork commits in order:

| Commit | Feature |
| --- | --- |
| 2ef9123256876f48dc2d0bf76b8aef533f15b67f | Cancel queued uploads for released pieces |
| 69564964ecc5dc3d030cfc547d02fa0506456e5f | Split oversized indirect dispatches into four parts |
| 451cf6b7ef8cad7be1a026e88c8ed33b0b8ff20f | HDR paper white, display detection and metadata |
| dae497b13d5ff054c4841e0941eb4e80e16d3aec | Filled texture levels and critical culling pipeline waits |
| f0fcc23866c091b89c2273b7b5a88497009fa0bf | Offline shader/pipeline precompilation |

After these commits, integrate RicerBoy/DropItLikeItsHot PR #205 (HDR overlay PQ cache and scRGB lookup table). Fetch its live PR head each rebuild; adapt the isolated changes to our tree, never merge the entire fork ancestry. If the head changes beyond the reviewed port, stop for adaptation rather than silently using an older revision.

On every maintenance run review the fork's current main, release and relevant feature branches for changes to the selected features, including RR, texture/culling, precompile, upload cancellation, indirect dispatch and HDR. Original commit SHAs are provenance anchors, not a policy to ignore newer fixes. Record dispositions and port applicable updates; do not import unrelated features. Automatic exhaustive fork discovery during local rebuild is still outstanding.

The additional XMA audio patch 0ccc025c653b756e30a310634de50d4598c8cbe5 is explicitly excluded. Fresh attempts use #1955 as the sole canonical successor to #763/#1143. Retain #763's archive and conflict handler only for historical pinned attempts. The texture/culling and precompile commits are targeted ports rather than wholesale replacement of newer upstream source. Retain source attribution and applicable licenses.

Pin and audit Lynat1k/larp@3b4136473fefc56d970925933cd05fd0143bcad8 as a separate opt-in #433 integration. The approved sample sets LARP_PRESENT_WAIT=1. Historical attempts without that pin retain their original stack.

Replay the six [DILIH 1.2.3 groups](DILIH-v1.2.3.md) from exact archived revisions. Keep each independently reversible, preserve the complete slab refill policy, and keep experimental buffer-ahead opt-in.

Additional selected fork items (after PR #205): HDR10 PQ frame-generation/plane fix c1b903f36dedec2bd14ef5f8d8454bbbc4148a52; PR #197 (missing direct mip normalization only); PR #108 (opt-in LARP_COLOUR_FIRST, preserve current lasting/quad policies); 96212805248c2b83531fc4c0b1dab54c24e73082 (conservative compute translation/retry and refused-dispatch indirect guard). Fetch live heads of #197 and #108; stop if changed until their ports are reviewed. Do not add PRs #107, #110, #114 or #172 in this batch. The additional 9621280 CLI, DRED and host capability reporting are not included in this reliability-focused port; preserve current upstream host reporting.

### Patch archive layout

| Location | Contents |
| --- | --- |
| [patches/larpcity/larp](../patches/larpcity/larp//) | Source PR diffs for larpcity/larp |
| [patches/RicerBoy/DropItLikeItsHot](../patches/RicerBoy/DropItLikeItsHot//) | Source PR diffs for DropItLikeItsHot |
| [patches/standalone](../patches/standalone//) | Source commit diffs grouped by owner and repository, named by full SHA |
| `compat-<stem>/` beside the source diff | Patch-specific PowerShell adaptations, compatible patch variants, and supporting Rust tests or modules |

Keep source archives identical to the reviewed upstream diffs. The updater uses native Git integration and reviewed fallbacks. Archives for stacked PRs such as #1012 and #1013 can overlap. A compatibility patch can be a reviewed replacement diff or an additional delta, as specified by its caller. Multi-commit DILIH release ports live beside the group's first source commit. See [DILIH release provenance](DILIH-v1.2.3.md) for group members and [the patch index](../configuration/patch-archive-index.json) for blob IDs and historical port paths.

The updater uses adjacent compatibility files for [Ray Reconstruction](../patches/standalone/RicerBoy/DropItLikeItsHot/5e7292bb73a159731933d811bf557787719bd534.patch) and the [wheelchair fix](../patches/standalone/GreedTV92/CNF-Mouse-Keyboard/fd74c9f0f18d5c990b2b8f86d4a663f87ba72e07.patch). PR #205 uses its source archive as input to its compatibility script.
- `Apply-SelectedForkPorts.ps1` handles the four newest ports, including source edits for #197 and #108.
- `patches/standalone/RicerBoy/DropItLikeItsHot/compat-f0fcc23866c091b89c2273b7b5a88497009fa0bf/compat-f0fcc23866c091b89c2273b7b5a88497009fa0bf-app.rs` and `patches/standalone/RicerBoy/DropItLikeItsHot/compat-f0fcc23866c091b89c2273b7b5a88497009fa0bf/compat-f0fcc23866c091b89c2273b7b5a88497009fa0bf-gpu.rs` are adapted source modules used by the offline precompile port.
- Archive naming: `<owner>-<repository>-PR<number>.patch` or `<owner>-<repository>-commit-<full-sha>.patch` for standalone commits. Do not invent PR numbers.
- Archive freshness is separate from live integration. The December 8 refresh captures #1049, #1552, #1012 and #1013 and the other changed active heads as complete merge-base-to-head Git diffs. The pinned manifest records their exact head revisions and audit evidence.

## 3. Exclusions and deliberate omissions

- Upstream PRs #1142, #1416, #1601 and #1418: experimental HDR changes excluded after visual regression.
- Fork XMA patch `0ccc025c653b756e30a310634de50d4598c8cbe5`: excluded; #1955 replaces #763 in fresh attempts.
- Fork PRs #107, #110, #114 and #172: reviewed candidates, not active in this batch. Older Victory architecture requires additional work.
- No wholesale fork merge, native DXR overhaul, unrelated launcher or experimental features.

## 4. Validation checkpoints (2026-12-07)

| Checkpoint | Upstream main | Source result | Validation |
| --- | --- | --- | --- |
| Original 26 items | `3a4c0c7829b8d07d7fb9cdcdf45763f685686468` | `dd8a1687a310e4b65089dceebc900c87c5c613b3` | Windows optimized release compiled and deployed; executable verified stripped. |
| 27 items including PR #205 | `16a6aa1ff575a852311550f4ecc712c8a19d0101` | `c7be1c80fe9497c44214e1aaa490794536f6a335` | PatchOnly passed; compilation not confirmed by this log. |
| Current 31 items | Live main at rebuild | Custom updater revision `638027f` | PatchOnly subsequently passed (see latest checkpoint below); Windows build and gameplay validation pending. |

These historical checkpoints predate the 38-item replay below. PatchOnly validates source assembly.

## 5. Rebuild on Windows

In Developer PowerShell for VS 2022, with Rust and Git installed:

    cd D:\work\larp-updater-source-custom
    git pull --ff-only
    .\scripts\build\Rebuild.ps1 -Latest -AuditOnly
    .\scripts\build\Rebuild.ps1 -Resume -AuditReview <review.json> -PatchOnly
    .\scripts\build\Rebuild.ps1 -Resume -BuildOnly -RunTests

Rebuild.ps1 clones the custom repository if absent, otherwise fast-forward pulls it, then invokes the updater. It refuses to overwrite tracked changes or a non-Git nonempty directory. A fresh build fetches upstream into `build`; a resume replays verified pinned inputs. BuildOnly compiles and tests without deployment. Use `Deploy-ValidatedBuild.ps1` for deployment and rollback.

`-Resume -PatchOnly` replays the active attempt in the nested checkout. `-Latest -AuditOnly` fetches fresh refs and records a new attempt for audit before source assembly.

Builds, audits, deployments and rollbacks stream into `build\logs\latest-build.log`. A retry appends to the live log and the pinned attempt's archive. Per-invocation details are in `build\logs\runs`; per-attempt archives are in `build\logs\attempts`. See the [live monitoring command](README.md#watch-the-live-build-log).

## 6. Maintenance policy

Refresh upstream and inspect the exact revision before editing. Keep owner/repository-qualified PR patch archives synchronized with reviewed PR revisions. Fetch refs/heads/main from https://github.com/larpcity/larp.git and every selected refs/pull/<number>/head for fresh attempts. Explicit resumes verify and replay the recorded inputs. Abort on fetch or unresolved merge failure. Log the exact revisions. Preserve all existing selected features unless explicitly instructed otherwise. Use the repository root layout described in the README. Commit validated changes and push to `origin/main`, verify the remote SHA and report it. Never force-push or include unrelated user changes, credentials, game files, binaries, build output or diagnostics. The build folder is ignored.

The archived PR diffs describe their respective merge-base-to-head changes; for stacked PRs they can overlap. A patch archive is not evidence of a successful source integration or Windows build.

Review the fork's current main, release and relevant feature branches during maintenance and port applicable changes. The local rebuild currently fetches the selected fork PR heads and original commit objects; exhaustive automatic discovery and adaptation of newer standalone fork changes on every rebuild is still outstanding. Do not claim this is already implemented. Keep this inventory and AGENTS.md updated whenever selected features, source fidelity, omissions, or validation status materially change.

## 7. Sample launcher and optional NVIDIA runtimes

The [sample launch.ps1](../samples/launch.ps1) is based on the latest user-supplied launcher (2026-12-07), with approved tuning: 16 ms graphics pipeline wait budget, multi-drop disabled, colour-first enabled, and above-normal XMA decoder priority. It preserves Series X/S, Intro, game-dir.txt, options.ini, cache/data/log and existing custom settings. DLSS versus DLSS-RR and frame generation are selected in F10, not forced by the sample. It is a sample, not an automatically installed file. The updater never replaces an existing launch.ps1. Streamline uses its normal bin/streamline discovery path; the external MFG DLL path is explicit.

### Install directory layout

The examples below assume the existing package at D:\Games\Grand Theft Auto VI\CNF-Larp. For another installation, substitute its path. The sample belongs in the package's bin directory, not in the repository checkout.

    CNF-Larp\
      game-dir.txt
      options.ini
      bin\
        larp.exe
        launch.ps1
        streamline\
          sl.interposer.dll
          sl.common.dll
          sl.dlss_g.dll
          sl.reflex.dll
          sl.pcl.dll
          nvngx_dlssg.dll
          ... other signed production SDK files ...
        dlss\
          nvngx_dlss.dll
          nvngx_dlssd.dll
          nvngx_dlssg.dll
        mfg\
          MFGUnlocker.dll
        fsr\
          ... existing FSR runtime ...
      cache\
      data\
      logs\

### NVIDIA Streamline

1. Close LARP. Back up existing runtime folders before replacing them. Do not delete game data, saves, settings or caches.
2. Download the Windows x64 production SDK from [NVIDIA's official Streamline releases](https://github.com/NVIDIA-RTX/Streamline/releases). As checked on 2026-12-07, the latest release is [2.14.16 x64 SDK ZIP](https://github.com/NVIDIA-RTX/Streamline/releases/download/v2.14.16/streamline-sdk-v2.14.16.zip). Do not use aarch64, arm64ec, development/debug builds or source-only ZIPs. This version is a verified download choice, not a certified LARP runtime compatibility baseline; retain a known-working version if already installed.
3. Extract the ZIP to a temporary directory. Use the signed production DLLs under bin/x64 in the extracted SDK. Copy the six required files shown above from that same release into CNF-Larp/bin/streamline; retain applicable license notices. Keep companion production DLLs together if required by the selected runtime. Do not mix sl.* DLL versions. Do not install these DLLs in System32.
4. For DLSS Super Resolution and RR, keep NVIDIA's signed nvngx_dlss.dll and nvngx_dlssd.dll in bin/dlss; for consistent frame generation keep nvngx_dlssg.dll there too. These can be taken from the SDK's production binaries where provided, or the official [NVIDIA DLSS SDK releases](https://github.com/NVIDIA/DLSS/releases). Do not overwrite a known-working model set without backing it up. Use the same compatible DLSS-G model in both folders to avoid loading different versions through different backends.
5. Check the downloaded NVIDIA DLL signatures in PowerShell before using them. LARP also verifies the Streamline interposer by default; do not set LARP_STREAMLINE_VERIFY=0 to bypass a failure. See NVIDIA's [programming guide](https://github.com/NVIDIA-RTX/Streamline/blob/main/docs/ProgrammingGuide.md).

Example after extracting the SDK (adjust the extracted path):

    $root = 'D:\Games\Grand Theft Auto VI\CNF-Larp'
    $sdk = 'D:\Downloads\streamline-sdk-v2.14.16\bin\x64'
    $sl = Join-Path $root 'bin\streamline'
    $required = @('sl.interposer.dll','sl.common.dll','sl.dlss_g.dll','sl.reflex.dll','sl.pcl.dll','nvngx_dlssg.dll')
    foreach ($name in $required) {
        $file = Join-Path $sdk $name
        if (-not (Test-Path -LiteralPath $file -PathType Leaf)) { throw "Missing $file" }
        $signature = Get-AuthenticodeSignature -FilePath $file
        if ($signature.Status -ne 'Valid' -or $signature.SignerCertificate.Subject -notmatch 'NVIDIA') {
            throw "Unexpected signature: $file"
        }
    }
    New-Item -ItemType Directory -Path $sl -Force | Out-Null
    foreach ($name in $required) {
        Copy-Item -LiteralPath (Join-Path $sdk $name) -Destination $sl
    }

### External MFG Unlocker

1. Download the external DLL only from [dashdogy/MFG-Unlocker releases](https://github.com/dashdogy/MFG-Unlocker/releases). As checked on 2026-12-07, [v1.7.3 ZIP](https://github.com/dashdogy/MFG-Unlocker/releases/download/v1.7.3/MFGUnlocker-v1.7.3.zip) is latest; the publisher provides [SHA256SUMS.txt](https://github.com/dashdogy/MFG-Unlocker/releases/download/v1.7.3/SHA256SUMS.txt) for the archive and DLL. Check SHA-256 against those values before loading. This is third-party code, not an NVIDIA DLL.
2. Extract MFGUnlocker.dll and copy it to CNF-Larp/bin/mfg/MFGUnlocker.dll. LARP explicitly loads this file, so do not rename it to winmm.dll, install an additional proxy next to larp.exe, or place it beside the title's executable. Use only one external copy. The generic mod installation guide describes proxy loading for other games; this LARP integration uses its explicit DLL path.
3. Enable DLSS frame generation in the game settings. The sample sets LARP_FG_BACKEND=streamline and LARP_MFG_UNLOCKER=1 with LARP_MFG_UNLOCKER_DLL pointing to the external DLL. Backspace opens the external mod menu when it is loaded. Available multipliers depend on GPU, driver and runtime; they are not guaranteed by the sample. RTX 40/50 support and the optional built-in unlocker are described in upstream PR #1558 environment documentation. On RTX 20/30, external NGX detours may interfere with DLSS upscaling; check logs.
4. If using the built-in unlocker instead, omit the external DLL path and ensure no external auto-discovery copy is present. To disable MFG entirely, remove both the enable variable and explicit DLL path; setting the path alone can enable loading. For troubleshooting, test native NGX without the external mod before changing multiple components at once.

Example after downloading and checking the publisher's checksum (adjust the extracted path):

    $root = 'D:\Games\Grand Theft Auto VI\CNF-Larp'
    $source = 'D:\Downloads\MFGUnlocker-v1.7.3\MFGUnlocker.dll'
    Get-FileHash -LiteralPath $source -Algorithm SHA256
    # Compare to the publisher's SHA256SUMS.txt before copying.
    $dest = Join-Path $root 'bin\mfg'
    New-Item -ItemType Directory -Path $dest -Force | Out-Null
    Copy-Item -LiteralPath $source -Destination (Join-Path $dest 'MFGUnlocker.dll')

### Use the sample

Review the script first. To preserve your working launch.ps1, copy the sample under a different name:

    $root = 'D:\Games\Grand Theft Auto VI\CNF-Larp'
    Copy-Item -LiteralPath '.\samples\launch.ps1' -Destination (Join-Path $root 'bin\launch-sample.ps1')
    & (Join-Path $root 'bin\launch-sample.ps1')

The script intentionally clears inherited LARP_* environment variables, so put any desired overrides inside your installed launcher after that reset. It enables HDR and uses the existing game-dir.txt and options.ini. The sample does not force DLSS-RR or frame generation. The approved settings are LARP_PIPELINE_WAIT_MS=16, LARP_PIPELINE_WAIT_MULTI_DROP=0, LARP_COLOUR_FIRST=1 and LARP_XMA_PRIORITY=1. Review settings for your own GPU.

Check logs/play.log for the selected Streamline backend, plugin initialization, MFG DLL load and RR availability. Check the external MFG log/menu if it fails. A successful LARP build alone does not validate any downloaded runtime DLL combination. Preserve your existing working DLLs and record versions/checksums when testing upgrades. No third-party binaries or user game data are stored in this repository.

### Optional performance A/B test (2026-12-07)

The sample's approved pipeline/audio settings are applied after clearing inherited LARP variables. The supplied [sample options.ini](../samples/options.ini) sets frame_rate = 30 and stream_budget = default. Copy it to the installed package root (beside game-dir.txt), not bin/, after backing up any existing options.ini. Choose 2x frame generation separately in F10; the sample INI does not control frame generation. Neither sample file is deployed automatically. Keep DLSS or DLSS-RR selectable in F10. The optional NVIDIA profile command `larp.exe nv-profile --mb 2048` is a separate administrative action, not executed by the launcher; check `nv-profile --help` before using it. On a 32 GiB system with sufficient SSD space, a separate page-file experiment of 32768 MiB initial / 65536 MiB maximum can increase commit headroom; it does not increase physical RAM. Do not install Blackwell-only shader sidecars on Ada merely because a tuning guide recommends them. These settings are test candidates, not benchmark-proven defaults for every system.


### 2026-12-07 full-stack PatchOnly checkpoint

All 31 integrations passed on upstream `eb85fe362f24b4c7379e20e68ad657e33910d0b6`, resulting in detached source `64672ffd7fa95666a86d70f1eddbadc8eebdd8e0`. Live heads #1552 `bf24f354dee7135c1698d995be6cb4b958b76cc3`, #1012 `1d00378bdd52c4912ba253f861ab3d50f5bfdb17`, #1013 `b656fad5d4b2406eebde7cd12a5259f985c0ebe3` merged cleanly. All eleven fork integrations passed, including the four newest ports. The 9621280 patch applied with reduced context on two fragments. Windows compilation, regression tests, installation and gameplay remain unverified for this checkpoint. This is not a pin.


## Measured-performance batch

### Approved readback, warm startup and GPU-owned holds

| Replay order after #2016 | Approved upstream head | Reference merge base | Invariant |
| --- | --- | --- | --- |
| [#2999](https://github.com/larpcity/larp/pull/2999) / [archive](../patches/larpcity/larp/PR2999.patch) | a989f0b58ad195dc05026ec27b4fe638dea12f2d | e8ab3cf4e9825cf5262eda311b1053cd1faa5967 | 32 MiB readback/shared heaps, 128 MiB card/upload heaps, and the per-kind boundary check. Maintain the selected upload preallocator. |
| [#2843](https://github.com/larpcity/larp/pull/2843) / [archive](../patches/larpcity/larp/PR2843.patch) | 4f5fb88fe0a60cb2680c6fb5517ad40e87e50057 | fb79b97751a1466ca4ccab293bd441c0ca4a2055 | Maintain the Windows adapter/driver/PIX blob scope, warm-manifest identity, cold-compile gate, precompile and in-play wait policies. |
| [#3090](https://github.com/larpcity/larp/pull/3090) / [archive](../patches/larpcity/larp/PR3090.patch) | ae1c722280fcbeb8899e5838e719429b0c997217 | c38637fd6c9791db09298ed51da6d3817df77cd8 | Preserve GPU-owned resource ownership, cross-list dependencies and fence/retirement handling alongside the existing slab and buffer-ahead policies. |

On upstream f541e3ec0c7743353ec2cda882b547605320f181 each isolated Windows GPU suite passed before combination: #2999 passed 412, #2843 passed 419, and #3090 passed 413, with zero failures and 29 ignored per run. The three features are source-level changes and add no launcher switches. Keep the five verified upstream retirements and the two historical approved omissions. Other active integrations remain selected.

### Approved December 8 stack changes

- DILIH DirectStorage [`ccc88424`](https://github.com/RicerBoy/DropItLikeItsHot/commit/ccc884247e53dfd8da05744179a3b740f9712802) uses oldest-batch scheduling within each priority and targeted worker wakeups. The [port](../patches/standalone/RicerBoy/DropItLikeItsHot/compat-ccc884247e53dfd8da05744179a3b740f9712802/compat-ccc884247e53dfd8da05744179a3b740f9712802.patch) preserves upstream mip cancellation and has queue-order and staging regressions.
- DILIH heap preallocation [`9ec0a3ae`](https://github.com/RicerBoy/DropItLikeItsHot/commit/9ec0a3aef54d2a52da919e1b0901d17aa3f8a833) and its worker prerequisite [`802efb97`](https://github.com/RicerBoy/DropItLikeItsHot/commit/802efb97a0408dbbf85cbe9a33bdebe1a46686df) are replayed as one [opt-in port](../patches/standalone/RicerBoy/DropItLikeItsHot/compat-802efb97a0408dbbf85cbe9a33bdebe1a46686df/compat-802efb97a0408dbbf85cbe9a33bdebe1a46686df.patch). Keep the heap worker off by default pending long-session memory measurements.
- [#2811](https://github.com/larpcity/larp/pull/2811) at `d012725cc41dac878072057d839619533b4dad9b` addresses stale shader user data on NVIDIA graphics. The merge preserves upstream host-float lowering and keys the cache on both settings. The fix activates automatically. The [runtime controls](Runtime-Configuration.md#dilih-124-and-nvidia-shader-controls) describe the supported launcher options.
- The user approved omitting #1413 and #1959. The audit retains both identities for provenance and records the approved removal as distinct from upstream parity. The original patches remain available for pinned replay. The existing five upstream retirements stay in effect. DLSS-RR, #1012/#1013, #1049 and #1874 remain selected.

All 38 items passed Windows PatchOnly for attempt `20261207-081703-479`, upstream `018661f509a2e36ab9c48fa058a5b6f511e5bbcd`, and updater `34484cbea6173ee1729dfed74bae4db86facdd86`. The result was `1488bf67c48d8c910addb992c5a4d9247f5a05f0` with tree `2d1df037d831e2828811b3e3d5c6e024559ae942`. The full source diff passed `git diff --check`. Compilation, regression tests, deployment and gameplay remain outstanding for this checkpoint.

The combined rebuild entry point can run installed offline precompile after deployment. Its log is `logs/precompile.log` under the installation root. `-SkipPrecompile` opts out and `-PrecompileJobs N` sets the worker count (1–64). Standalone deployment and rollback leave the caches alone. Offline compilation uses standard environment paths and honors an explicit shell `LARP_PIPELINE_CACHE_DIR`. Precompile status is separate from deployment status.

The table records historical batch inputs. The December 8 approval above controls the omission of #1413 and #1959 in the current stack.

| Additional order | PR | Pinned head | Classification | Integration details |
|---:|---|---|---|---|
| 32 | [#1964](https://github.com/larpcity/larp/pull/1964) / [patch](../patches/larpcity/larp/PR1964.patch) | `b40778eb47208cf13e34db954d13c046f47c07a1` | Direct merge | Compute classification GPU time |
| 33 | [#1965](https://github.com/larpcity/larp/pull/1965) / [patch](../patches/larpcity/larp/PR1965.patch) | `51206d09f08c8d6f540a9b164741e48359d75ead` | Direct merge | Radix sort GPU time |
| 34 | [#1966](https://github.com/larpcity/larp/pull/1966) / [patch](../patches/larpcity/larp/PR1966.patch) | `7ed76cbe3955761b53d463d728d002736b1334b7` | Adapted merge | Retains wave-reduction guards and voxel-foliage policy tests. |
| 35 | [#1926](https://github.com/larpcity/larp/pull/1926) / [patch](../patches/larpcity/larp/PR1926.patch) | `b1f80f49dd609f82b0c10d0067b49e5998ef75ea` | Direct merge | Mapping CPU time |
| 36 | [#1874](https://github.com/larpcity/larp/pull/1874) / [patch](../patches/larpcity/larp/PR1874.patch) | `ab8f9167894e2227f104b4ac4b9219e912cdbc17` | Direct merge | Shader translation and cold PSO time |
| 37 | [#1983](https://github.com/larpcity/larp/pull/1983) / [patch](../patches/larpcity/larp/PR1983.patch) | `1f13fcab6fe5484561bb92b1339a6176d44af0c5` | Adapted merge | Retains normalized placement parsing, hybrid CPU masks, locked descriptor retirement, both host exports and the budgeted background writer. |
| 38 | [#1959](https://github.com/larpcity/larp/pull/1959) / [patch](../patches/larpcity/larp/PR1959.patch) | `8a3f40d385b77aa355bac3a64090aea998cb2e85` | Adapted merge | Retains indexed copy runs, early fence signaling, retirement buckets, the upstream suspend test, both incoming async tests and independent runtime kill switches. The cross-queue regression waits for the CPU worker before checking fences while the GPU gate remains closed. |
| 39 | [#1025](https://github.com/larpcity/larp/pull/1025) / [patch](../patches/larpcity/larp/PR1025.patch) | `d6310f965cffccce02ecef48c8fbff4ab0756242` | Validated | Scope resource refresh eviction and preserve range generations, retirement and published bounds. |
| 40 | [#759](https://github.com/larpcity/larp/pull/759) / [patch](../patches/larpcity/larp/PR759.patch) | `f8fed2e5026b644e6c4d4eba08be85d24cf63c12` | Validated | Use native FP16 on capable adapters, preserve fallback and scope shader/PSO cache keys. |
| 41 | [#2264](https://github.com/larpcity/larp/pull/2264) / [patch](../patches/larpcity/larp/PR2264.patch) | `e0fe9d2509c71917920ffc4b9735c015f037b310` | Validated | Add guarded AVX2/FMA convolution on top of upstream #1824 and retain scalar DSP. |
| 42 | [#2016](https://github.com/larpcity/larp/pull/2016) / [patch](../patches/larpcity/larp/PR2016.patch) | `9f8facb83dbd13d1b82f31b587c264036778faaf` | Approved, adapted merge | Merge after the release ports, pipeline compatibility and #433. Lease cached translations, reclaim outside the COM/upload locks and retry supported Windows allocations once. Preserve the shader pack, replacement variants, filtered dumps, shared binding plans and normal upload-arena trim. The sample sets `0` for unlimited normal retention. `512` remains a comparison setting. |

### Approved resource refresh, FP16 and audio batch

The first audited replay of the approved batch pinned upstream `399096496474f22781c0774729ada2a82031f922`. The review found complete upstream parity for five historical integrations. Their approval history and archives remain available for pinned replay.

| Historical PR | Upstream replacement | Preserved behavior |
| --- | --- | --- |
| [#1419](https://github.com/larpcity/larp/pull/1419) | `a9d77b8618a2d1b492d37d549361da2af53a4549` | Contended descriptor reads retry until publication. |
| [#1161](https://github.com/larpcity/larp/pull/1161) | `040205745bba4723a74d7e0bb5143d279289551b` | Copy-queue fence signaling, with #1959's async additions retained. |
| [#1450](https://github.com/larpcity/larp/pull/1450) | `6308c71d9b34db55ca2dad1d962642defc8f30c1` | WDDM resource and heap priority tiers and the existing opt-out. |
| [#1313](https://github.com/larpcity/larp/pull/1313) | `832d1888ca17398b460116923bee6f3d5b9c6657` | Retry incomplete catalog writes without losing completed keys. |
| [#1926](https://github.com/larpcity/larp/pull/1926) | `b217c7ea49904c8276462744cac09a6ebeb40ef4` | One-pass title view range alias lookup. |

The audit checks the exact regressions for these replacements. The current replay also keeps #1074's wait budget alongside upstream quad prewarm, ports #1874's descriptor and widening changes onto #2233's fixed lowering state, and maintains PIX marker ordering across #1959's async submission. The #759 merge preserves the fixed-wave retry and both GPU capability inputs in shader cache identity.

| Archive | Reviewed head | Merge base |
| --- | --- | --- |
| [#1049](../patches/larpcity/larp/PR1049.patch) | `4bb3170cfe9162ba7d3b8b492411a1a5eb3f69e5` | `19d6bdbcf5aadbbb9525e0205b79e154f6947b61` |
| [#1012](../patches/larpcity/larp/PR1012.patch) | `2ab04dbeb98285ed1644b04bde38c58eff28125f` | `018661f509a2e36ab9c48fa058a5b6f511e5bbcd` |
| [#1013](../patches/larpcity/larp/PR1013.patch) | `29a522e3f07213c95a23a8eebfc489dae7b14484` | `018661f509a2e36ab9c48fa058a5b6f511e5bbcd` |
| [#1983](../patches/larpcity/larp/PR1983.patch) | `27bd1216068ceba89800764713e2f4cdd451a0d8` | `13e71fe84009bd3fe9a8832f9b9776dd4b3195c4` |
| [#1025](../patches/larpcity/larp/PR1025.patch) | `d6310f965cffccce02ecef48c8fbff4ab0756242` | `5eb9796ab66e2b3ec6083ef23da3a6822d45df5b` |
| [#759](../patches/larpcity/larp/PR759.patch) | `f8fed2e5026b644e6c4d4eba08be85d24cf63c12` | `555f453167d550a2a0eeac8b683fda6920b2c91f` |
| [#2264](../patches/larpcity/larp/PR2264.patch) | `e0fe9d2509c71917920ffc4b9735c015f037b310` | `13e71fe84009bd3fe9a8832f9b9776dd4b3195c4` |
| [#2016](../patches/larpcity/larp/PR2016.patch) | `9f8facb83dbd13d1b82f31b587c264036778faaf` | `5807999432e8636aa619180ee2defe1999cb8c0e` |

The approved #2016 head plus its adaptations passed on the deployed snapshot's source baseline `f0648b9ecc7db00efa1b4afdc5ed142a502f1480` in an isolated checkout. The resulting tree `7c6282e52ecf75511d481630e42fe8a3f0ab70f7` passed 1,088 workspace checks (48 ignored in that invocation, 4m 44s) and all 15 supplemental D3D12/DXC cases (9.81s), including both submission modes and native PSO blob scoping. The workspace still reports the existing unused `has_pending_async_work` helper warning. Windows PowerShell 5.1 parsed the scripts and passed the resolver fixtures. Fresh-stack replay, snapshot publication and the warmed-route gameplay comparison remain pending.

Attempt 20261207-105417-228 passed with source da077bd4f00dd57a4bb3f1d7a330690d910f05d1 and tree 4d2686b965f6ceb24f0ea21cbf002255f9f85e43. Windows workspace tests passed 959 checks (45 ignored by default), and 15 supplemental checks passed across default and synchronous submission modes. Release compilation took 71.583 seconds. Verified 249 shader checksums and executable SHA-256 36E4CFCEC46CA27AE87B6AD9E7911E0FD5EE62CBB9AE5EC38AC41BD499DBB0F6. The manifest records the compiler warnings and individual test results. Gameplay A/B remains pending. [Published build manifest](https://github.com/fsamareanu/CNF-Larp-Custom/blob/snapshots/build/20261207-113004-808-da077bd4f00d/build.lock.json)

### 2026-12-07 pinned Windows build checkpoint

- Attempt `20261207-081703-479` replayed all 38 integrations on upstream `018661f509a2e36ab9c48fa058a5b6f511e5bbcd`. The initial tree matched `2d1df037d831e2828811b3e3d5c6e024559ae942` before repair. The two source changes were confined to the offline precompile port and the D3D12 cross-queue regression.
- `Rebuild.ps1 -Resume -BuildOnly -RunTests` passed with updater `06b10ba1fd709fb503219e070e5142df0c38837c`, source `4b51a10954bc97c9ab61af713ae192f3099f493b`, and tree `2528aa3073313dd9c740b0f8d22c7e763e5612da`. Rust 1.98.1 compiled the optimized Windows MSVC release in 44.42 seconds. The workspace test invocation ran for 3 minutes 18.70 seconds with 866 passed, zero failed and 41 ignored by default.
- Fourteen distinct supplemental D3D12/DXC checks passed on an RTX 4090. The cross-queue test passed with default async submission and with the process-local synchronous setting. The workspace suite covered speculative retry and pipeline writer saturation, hybrid placement masks, indexed copy runs and async fence lifetime. Remaining opt-in cases require fixtures, hardware or manual benchmarks. The test build emitted two existing visibility warnings in the overlay tests.
- The stripped x64 executable SHA-256 is `65BE91FC5A9749C8270F61278FB3545EC2458130C8DC57117D5665B5546C6BD0`. All 180 DXIL files and 69 shader sidecars matched the manifest. Both remote refs matched their verified commits. [Source snapshot](https://github.com/fsamareanu/CNF-Larp-Custom/tree/snapshots/source/20261207-090117-930-4b51a10954bc) · [Build manifest](https://github.com/fsamareanu/CNF-Larp-Custom/blob/snapshots/build/20261207-090117-930-4b51a10954bc/build.lock.json)
- Deployment, gameplay and installed offline precompile remain unverified for this checkpoint.

### 2026-12-07 logged Windows replay

- Windows PowerShell 5.1 ran `Rebuild.ps1 -Resume -BuildOnly -RunTests` for the same attempt with updater `dee810baca15669ba207b7513d9a78ca71bed575`. Source `7a177b126885242c6aec64a1ab48c74e36197b46` reproduced tree `2528aa3073313dd9c740b0f8d22c7e763e5612da`. The workspace suite finished in 3 minutes 49.15 seconds with 866 passed, zero failed and 41 ignored by default. The release command finished in 58.74 seconds.
- Verified the live log during the build. The final per-run log matched the appended records in both the consolidated log and the pinned attempt archive. The records include plain-text stdout and stderr, stage boundaries, the Cargo test results, command durations and the successful atomic Git push. Earlier failure and retry records were retained.
- Verified the stripped x64 executable SHA-256 `107BE1403831C11B470795742FBBDEF1FFFF11E7CB9B5BB4E27C718F9C7FA678`, all 180 DXIL files and 69 shader sidecars, and both remote refs. [Source snapshot](https://github.com/fsamareanu/CNF-Larp-Custom/tree/snapshots/source/20261207-092120-260-7a177b126885) · [Build manifest](https://github.com/fsamareanu/CNF-Larp-Custom/blob/snapshots/build/20261207-092120-260-7a177b126885/build.lock.json)

### 2026-12-07 pinned deployment

Snapshot `20261207-092120-260-7a177b126885` from attempt `20261207-081703-479` was deployed using the existing staging and rollback transaction. The installed executable SHA-256 matched the logged replay above and all 249 installed shader files were verified against the published manifest.

The backup directory is `backups/20261207-132629-029-7a177b1` under the installation root. Its executable hash is `B98443E05806B1DCB615C6D806635156AC251225A13D093FD9CBC039FF774CF7`. The executable and all 249 backup shader files were verified against the [previous published manifest](https://github.com/fsamareanu/CNF-Larp-Custom/blob/snapshots/build/20261207-064739-771-f1ad99cc88c3/build.lock.json). The legacy rollback receipt and retained artifacts are in the local ignored build workspace. Deployment preserved the launcher, options, saves, game data and caches. Offline precompile and gameplay were left pending.

## Performance discovery

Both latest-build commands require discovery before the integration audit. The standalone **Check for performance improvements** command runs the same research and updates the inventory without rebuilding or deploying. Review open and unmerged work, recent PR updates and unintegrated commits, and development, release and feature branches in [larpcity/larp](https://github.com/larpcity/larp) and [RicerBoy/DropItLikeItsHot](https://github.com/RicerBoy/DropItLikeItsHot). Use the actual diffs, reviews, related issues and benchmark conditions. Check whether upstream or the existing custom integrations already supply the feature.

The [candidate inventory](../configuration/performance-candidates.json) records one entry per GitHub source URL. Append revisions in review order and preserve earlier decisions. A revision records a full SHA, HIGH/MEDIUM/LOW priority, expected benefit, upstream and custom-stack overlap, dependencies, risks, recommendation, evidence and disposition. Give highest priority to credible gains or fixes on the target hardware, medium priority to narrower or less certain gains, and low priority to weak evidence, significant overlap or unresolved risks. Use `REVIEWED` for a candidate pending a decision, `REJECTED`, `APPROVED`, `INTEGRATED` or `SUPERSEDED` as appropriate. Classify evidence as `MEASURED`, `THEORETICAL` or `UNAVAILABLE`, with source links and benchmark conditions when available. Historical decisions with undocumented heads stay in the historical section until a revision can be verified.

After every scan, set `latest_discovery` with `reviewed_utc`, the integrated `baseline` SHA, `sources` containing each repository `url`, observed `main` SHA and `coverage` notes, a `summary`, and a `recommendations` list of candidate `url` and exact `sha` pairs. The latest review covers changed candidates again before recommending them. Record coverage gaps explicitly, including inaccessible heads, diffs, review comments or measurements. Keep pending candidates outside the active integration lists. A new revision of an unintegrated candidate requires a new review and approval.

A fresh rebuild writes the recorded summary and pending recommendations to the centralized log before the audit. For a standalone scan, run `Rebuild.ps1 -PerformanceDiscoveryOnly` after completing the research and updating the inventory. That switch records the summary without refreshing the checkout or running a build. Include the same summary in the final report. Neither logging nor inventory edits authorize merging a candidate.

## Upstream integration audit

After performance discovery, run `Rebuild.ps1 -Latest -AuditOnly` for a fresh attempt on the approved stack. It pins upstream main and selected heads, records GitHub PR state and merge identifiers, checks ancestry, rebase and squash/patch-ID equivalence, and records changed paths, upstream path history and dependencies. The local report is `build/target/larp-integration-audits/<attempt-id>.json`. The historical 38-item inventory remains the provenance and review baseline.

For every report row, inspect the actual upstream implementation and tests in the pinned tree. Include configuration defaults and switches, custom behavior, and dependencies. Check independently implemented features and look for reversions. Supply a JSON review containing `schema_version: 1`, the matching `attempt_id` and `upstream` SHA, and an `integrations` array. Each row supplies the audit's `id` and `head`, one `classification`, and an `evidence` object with `implementation`, `configuration`, `dependencies` and `regression_tests` strings citing the reviewed evidence.

| Classification | Effective integration |
| --- | --- |
| `ACTIVE` | Apply the current reviewed PR or port. |
| `UPSTREAMED`, `SUPERSEDED` | Retire only with complete parity. Supply `upstream_paths` from the pinned tree and `required_tests` with exact regression names. |
| `PARTIALLY_UPSTREAMED` | Supply the same source and test evidence plus a checked-in `patches/.../compat-<stem>/compat-<stem>.patch` path relative to the repository root and `port_sha256`. Apply only the missing behavior. |
| `REVERTED`, `REVIEW_REQUIRED` | Stop until the missing behavior has a reviewed integration or complete parity is established. |

Resume with `Rebuild.ps1 -Resume -AuditReview <review.json> -PatchOnly`, then `Rebuild.ps1 -Resume -BuildOnly -RunTests`. The resumed build verifies the same inputs, applies the recorded actions and checks the required regression names against passing test output before publication. Preserve original patch archives and edit the documented inventory and reviewed resolver rules together with any retirement. Schema-2 manifests record effective decisions and their evidence. Historical pinned attempts without an audit remain reproducible and are identified as historical in the manifest.

## Build summaries

The updater writes `build/target/larp-snapshots/<snapshot-id>/build-summary.txt` in UTF-8 during artifact validation and stores the same bytes on the `snapshots/build/<snapshot-id>` branch alongside `build.lock.json`. It includes build and source identity, comparison with the previous locally validated snapshot, integration decisions, performance findings and pending approvals, conflicts and adaptations, source and sample configuration changes, hardware recommendations, compilation and regression results, warnings, artifact hashes and sizes, and remaining validation.

Each logged run also gets `build/logs/runs/<run-id>-build-summary.txt` alongside its execution log. Failures retain their stage, available evidence, diagnostics and blocker. Audit and patch-only runs report completion separately from validation. Deployment and rollback keep their own receipt, operation summary and verification log against the original snapshot ID. Historical published branches stay immutable. Historical summaries are tracked on custom `main` under `docs/summaries/<snapshot-id>/build-summary.txt` and copied beside their local manifests.

- [20261207-113004-808-da077bd4f00d](../docs/summaries/20261207-113004-808-da077bd4f00d/build-summary.txt)
- [20261207-103345-809-e3b07f832e84](../docs/summaries/20261207-103345-809-e3b07f832e84/build-summary.txt)
- [20261207-100628-494-aa938bc3fb80](../docs/summaries/20261207-100628-494-aa938bc3fb80/build-summary.txt)

## Deployment, regression tests and runtime configuration

The standalone deployer installed snapshot `20261207-113004-808-da077bd4f00d` on 2026-12-07. The executable SHA-256 was `36E4CFCEC46CA27AE87B6AD9E7911E0FD5EE62CBB9AE5EC38AC41BD499DBB0F6`. All 249 installed shader hashes matched the published manifest. The executable and shaders in `backups/20261207-153512-112-deploy-da077bd4f00d` matched the previous deployment manifest, and the backup contains the rollback receipt. The launcher and options retained their original checksums. Standalone deployment left caches alone, and the game was left closed.

`Deploy-ValidatedBuild.ps1` selects the newest validated published manifest and verifies local artifacts against it. Use `-SnapshotId` for a particular build. Schema-1 manifests remain supported when workspace tests were recorded and the compiled artifacts still match. New snapshots retain a local artifact copy under `build/target/larp-snapshots/<snapshot-id>/artifacts`. The entry point reads published refs and never contacts upstream source repositories. It logs verification, deployment and rollback into the consolidated log and applicable attempt archive. `-Rollback` verifies and restores the previous runtime from the latest deployment receipt.

BuildOnly runs the locked workspace tests and 15 supplemental D3D12/DXC invocations, including the cross-queue regression with default and synchronous submission. They use isolated caches under `build/target/larp-validation` and their detailed logs remain there. The manifest records counts, warnings, exit codes and durations. A registered test failure or zero-test run blocks publication.

The integrated environment reference includes the [custom environment-variable appendix](Environment-Variables.md). The two overlay test fixtures now use private Rust visibility to match their test-only callers.

Every fresh build and integration change requires a source audit of launcher variables, CLI switches and runtime settings before the final compile. Compare the previous validated source and both samples, document semantic changes and keep default-enabled controls implicit. [Runtime configuration audit and RTX 4090/i9-13900K reference profile](Runtime-Configuration.md)

## Resolver maintainability

The updater runs `resolver/Test-ConflictHandlers.ps1` before integrating and records the results in the centralized build log. Reusable handlers validate conflict boundaries, reviewed stage-2 evolution, additive Rust module declarations and independent test boundaries. The module resolver compares the actual staged three-way conflict and requires a whitespace-only or empty base region before retaining both additions. It rejects changed visibility, shared attributes and duplicate declarations. The independent test handler preserves the merged context and requires each caller's reviewed bodies and behavioral guards. It is used by the #1534 and #1966 resolvers.

Existing reviewed exact resolutions remain available. Context fallbacks verify base and incoming identities or compare reproduced conflict bodies, then check the requested transformation and staged result. Git rerere can cache textual resolutions, but an automatic replay cannot establish GPU or Rust semantics. The updater disables implicit rerere during integration and uses checked, versioned rules. API changes, partially upstreamed features and other patterns beyond the current handlers follow the maintainability review in [AGENTS.md](AGENTS.md#upstream-resilient-integration-policy).

Run the resolver-only fixtures with `powershell.exe -NoProfile -File scripts/tests/Test-ConflictHandlers.ps1`. After a handler change, replay a known pinned stack, compare the resulting source tree and run the normal build and regression gates before publishing.

### Maintenance workflow validation

- Reused attempt `20261207-081703-479` to build source `aa938bc3fb80f3c55ce791a1d2a90b31411c70e2` and tree `c3eaa8226e420e1d9d96744babb981805b69956b`. The 866 workspace tests passed in 253.605 seconds, 15 supplemental runs passed in 10.296 seconds, and release compilation took 61.420 seconds. Workspace and release warning counts were zero. The schema-2 manifest and all 249 retained shader files were verified. [Published manifest](https://github.com/fsamareanu/CNF-Larp-Custom/blob/snapshots/build/20261207-100628-494-aa938bc3fb80/build.lock.json)
- Offline audit validation covered all 38 saved candidates, the stacked #1012/#1013 relationship and fork commits with disconnected history. Disposable Git fixtures verified retirement, partial ports and the required regression gate. The next fresh attempt will run the live PR and source audit. No integration was retired in this pinned replay.
- Disposable runtime tests covered both manifest schemas, corrupt artifact rejection, normal rollback and recovery after an injected failure during the swap. The live installation still matched the earlier deployed manifest.

### Opt-in issue #433 workaround

Apply [Lynat1k commit 3b413647](https://github.com/Lynat1k/larp/commit/3b4136473fefc56d970925933cd05fd0143bcad8) after the reviewed source ports only when the attempt pins it. The [original standalone patch](../patches/standalone/Lynat1k/larp/3b4136473fefc56d970925933cd05fd0143bcad8.patch) applies only its ahead-present wait and parser. The legacy stack replays without this extra input. The default remains off. Test off/on with one fixed scene and FG off before drawing gameplay conclusions.

## December 8 targeted approved additions (pending Windows validation)

- [#1432](https://github.com/larpcity/larp/pull/1432) / [archive](../patches/larpcity/larp/PR1432.patch): `0d64cf6633c3b90cbc58b4834a78ab2120ec73ca`; worker-pool chunk stealing after the existing late performance batch. No shader cache impact or new controls. Preserve custom scheduling and validate panic/concurrency tests.
- [#3157](https://github.com/larpcity/larp/pull/3157) / [archive](../patches/larpcity/larp/PR3157.patch): `d51b1ecefe9225f0a6032a61ef4c7ad970173c0b`; optional NR, off by default. Includes #579; preserve RR, Streamline FG, HUDs, locales and runtime-only cache settings. No DLLs bundled.
- [#2811](https://github.com/larpcity/larp/pull/2811) / [updated archive](../patches/larpcity/larp/PR2811.patch): `26cd37f36396ef6216d4265966af0ab7a98f98b9`; existing selected slot refreshed; includes #3112 regression tests; no extra dependency. Keep vendor and host-float cache keys. Prior validated revision remains in Git history.
- [v1.2.6-rc.1](https://github.com/larpcity/larp/releases/tag/v1.2.6-rc.1) is already in upstream main; normal refresh brings all 17 commits, including #3033 fence lifetime, #3196 null sampler view, #3245 offset saturation, #2282 RT index buffer sizing, #2493 empty views, #2484 DRED addresses and #3179 audio fallback. Do not duplicate them. RC FPS within noise, no demonstrated memory saving.

This is a selection and reference-archive update, not a validated source snapshot. Complete the normal fresh audit, conflict resolution, release build and tests before merging or deploying.

## Approved wheelchair input port (pending validation)

[GreedTV92/CNF-Mouse-Keyboard fd74c9f](https://git.gtahub.st/GreedTV92/CNF-Mouse-Keyboard/commit/fd74c9f0f18d5c990b2b8f86d4a663f87ba72e07), GPL-3.0-or-later. [Adapted patch](../patches/standalone/GreedTV92/CNF-Mouse-Keyboard/compat-fd74c9f0f18d5c990b2b8f86d4a663f87ba72e07/compat-fd74c9f0f18d5c990b2b8f86d4a663f87ba72e07.patch) targets the existing upstream `vehicle.rs`, reuses its size-aware ECS slot helper, and classifies wheelchair drivers as passengers while retaining normal aircraft, driving and camera behavior. The tag lookup and bounded bitset regression are ported; fork-specific vehicle-type logging and duplicate helper rewrite are omitted. Runs after the new #1432/#3157 stack, never historical replays. No other MnK changes, binaries, settings or cache invalidation. Validate the tag regression and hospital scene, regular driving and flight. GitHub-only staging; native Windows replay/build/test pending.

## Selected-input refresh audit (December 8, pending native validation)

Upstream `06c7b8573e2062678a3f8ee3e463ee9abffc2d48`; DILIH `a8ddda47707643681334b024e603f76aee079c4f`. All 37 selected upstream PR heads checked. Five moved references refreshed (live-head selection unchanged):

- [#666](https://github.com/larpcity/larp/pull/666) / [archive](../patches/larpcity/larp/PR666.patch): `311f196a1dea6173d2a7bd57785824897e44ef45`. Strip decoder, preserve BC7 and tail contract; revalidate scalar parity.
- [#1558](https://github.com/larpcity/larp/pull/1558) / [archive](../patches/larpcity/larp/PR1558.patch): `f450d9f5206012650c07ceda7660277c8fe7a7df`. Retain native NGX history, Streamline matrix override, reactive mask; #590 is partial.
- [#1012](https://github.com/larpcity/larp/pull/1012) / [archive](../patches/larpcity/larp/PR1012.patch): `728f93de670d68fcf8feb181f08cc29172e5a149`. Keep painted medium HUD; merge before #1013.
- [#1013](https://github.com/larpcity/larp/pull/1013) / [archive](../patches/larpcity/larp/PR1013.patch): `ea7123c151158f38293e1a05141bc2dc81ed118f`. Stacked on #1012; retain large graphs, NVML, locales and NR settings.
- [#1964](https://github.com/larpcity/larp/pull/1964) / [archive](../patches/larpcity/larp/PR1964.patch): `b1ab02eb7626555dd6ff1d21b8461f1d2a6bb57a`. Retain NVIDIA Wave32 gate and opt-out; shader cache and replacement validation required.

#2811 is already refreshed. Preserve #1419, #1161, #1450, #1313 and #1926 as historical audited retirements and #1413/#1959 as approved omissions. No further full upstream parity established. #763 is superseded by [#1143](https://github.com/larpcity/larp/pull/1143) (`804e6665b12fe97f05a7a915dd1a45d461093b09`); its [reference archive](../patches/larpcity/larp/PR1143.patch) is staged for reconciliation with the custom bounded audio port, not yet selected. #3090 author [reported a follow-up gameplay hang](https://github.com/larpcity/larp/pull/3090#issuecomment-7499579016); recommend omission, not classified as upstreamed. DILIH selected PR heads unchanged; main delta launcher/package only. No full fork branch parity audit or Windows test performed.

## Canonical audio replacement (user approved)

Fresh attempts select [#1955](https://github.com/larpcity/larp/pull/1955) at reviewed head `20facd7772a99aaa76d4f8bd4389c23fc113dde7` in the former #763 slot. [Maintainer decision](https://github.com/larpcity/larp/pull/1143#issuecomment-7486774760) supersedes #1143 as duplicate of #1955. Do not apply #763, its bounded audio conflict port, or #1143 to new attempts. Retain archives and resolver for historical replay. Validate bounded mono/stereo streams, XMA buffer/context teardown, carry marker, denormal mode and placement integration. No native combined build claimed.

## Approved #3090 removal

User approved dropping [#3090](https://github.com/larpcity/larp/pull/3090) from fresh builds after the [author reported a gameplay hang](https://github.com/larpcity/larp/pull/3090#issuecomment-7499579016) in a follow-up release build and abandoned the PR. Keep the archive and original late-application order for historical pinned attempts. #2999/#2843 and all other selected integrations remain unchanged. This is an approved omission, not an upstream retirement.

## Approved pipeline policy replacement

Fresh builds omit #1074 and #1049. Apply #1642 before #1643 in the late performance phase. The refreshed #1642 (`12bc9969470925d27a7b8d5640846ef3697916f3`) uses upstream worker boosting. #1643 (`ddcb415d4188de5e058fc9a6463dbe7db2b687ad`) still names the historical #1642 as its parent, so replay its single-commit delta on the refreshed stack. `LARP_PIPELINE_WAIT_MULTI_DROP` is opt-in and limits repeated skips to non-lasting mesh pipelines with a positive wait budget. The sample sets it to `1`. #2811 must precede #2843 so the NVIDIA cache hash remains in manifest identity. Preserve historical replay and the original archived patch bytes.

Attempt `20261208-211921-530` pins upstream `4cca837568d80d2fc18f9d56168821ad0c1f9eed`, which includes #3951 (`447b9cb12d82df989f1f4181709ff635d5ddc605`). The DILIH DirectStorage port retains its queue ordering and wake policies with the upstream Windows seek-penalty gate. That attempt also pins #1534 at `3332cc35636f038fe0c8fa73063ed97976869770`, #1558 at `4dc024185959af033336f4a15e75dee8a6c448ed` and #759 at `2190e7a5142cbee5e49080c65ad1e60de032d62e`. The #759 adapter retains the hardware-gated native FP16 default and the corresponding shader cache identity.

## Frozen source reconciliation follow-up

See [Frozen-Patch-Repair-Notes.md](Frozen-Patch-Repair-Notes.md) for the supplied source-ZIP checks, guarded resolver ports and remaining native replay work. The input manifest is unchanged; no new feature selections were made.

### DILIH #205 frozen recheck
The existing selected HDR encoder port was rechecked on the supplied frozen source with the #1013 overlay and HDR paper-white predecessor sections applied. All three functional hunks pass full-context application; the original regression uses `rgba: None`. Frozen replay adds two focused Rust regressions from `patches/RicerBoy/DropItLikeItsHot/compat-PR205/compat-PR205-tests.rs` and requires strict context. See [repair notes](Frozen-Patch-Repair-Notes.md). The alpha-blended painted HUD uses a separate path. Full native validation pending.

## Approved DILIH #209 and runtime profile
Retain #197's existing targeted mip normalization and #205's HDR encoder port. Apply [#209](https://github.com/RicerBoy/DropItLikeItsHot/pull/209) accepted commit `7aebac1c7f7fbd4c235d8017f19ff39de4b8dbf4` as the [frozen-context weather port](../patches/RicerBoy/DropItLikeItsHot/compat-PR209/compat-PR209.patch), with original archive [here](../patches/RicerBoy/DropItLikeItsHot/PR209.patch). Default-on for the exact supported title; `LARP_WEATHER_FIX=0` opts out. The accepted fork commit is added to the frozen extra input list by explicit approval, all other source pins unchanged. Sample launcher enables the new opt-in controls and panel settings; see [Runtime-Configuration.md](Runtime-Configuration.md). Source-context checks passed; native replay, Rust tests and mission/save validation pending.

### DLSS Neural Rendering installation (RTX 4090)

See [DLSS-Neural-Rendering.md](DLSS-Neural-Rendering.md). The sample uses the existing `LARP_DLSS_PATH` folder for the separate `nvngx_dlssnr.dll`; obtain and build the verified compatibility DLL yourself.

## Source availability and permanent input archive

See [Input-Backup.md](Input-Backup.md). Every fresh attempt requires its exact checked-in archive inventory, saves a complete verified Git bundle, and can recover pinned source objects from the local cache or the custom repository's `archive/frozen-inputs` branch if an original source fetch fails. The archive workflow creates an independent copy without running upstream code. Native merge history is preserved. #3096 is the complete, atomic nine-file source port and is pinned after #521.

## Ordered shader correctness ports

Retain #521 before #3096 (shadow atlas), then #2998 (fog reconstruction bounds). #2998 at `1205bba80484faaed037e4627dd40ec51ed4fafc` is a distinct shader fix and uses `patches/larpcity/larp/compat-PR2998/compat-PR2998-after-3096.patch`. Both original archives and the adapted port are indexed. Do not apply #2998 twice or replace the shadow rules. #2840 is a redundant warning about the defect fixed by #3096; it remains unselected. #2941 and #2890 are not selected or classified as duplicates. Neither retained fix adds runtime switches. Native replay and shader regression validation remain required.

### Enhanced Ray Reconstruction inventory

The enhanced port also applies its [F10 compatibility patch](../patches/standalone/rickestrickster/larp/compat-fd57ece24c0cdc07cedf6851964406d573a682c2/compat-fd57ece24c0cdc07cedf6851964406d573a682c2-f10.patch). A settings regression checks both menu layouts for upscaler and DLSS5 NR visibility. See [F10 and startup overrides](Ray-Reconstruction.md#f10-and-startup-overrides).

| Integration | Source revision | Application and dependencies |
| --- | --- | --- |
| Enhanced RR | [Rickestrickster commit](https://github.com/rickestrickster/larp/commit/fd57ece24c0cdc07cedf6851964406d573a682c2) | Full original source diff archived. Apply the reviewed modules and hooks after the frozen stack. Preserve #1558 camera validation, the #3157 NR/Streamline handoff and the independent NVIDIA shader identity. |
| Thick 3D textures on `larp-rr` | [Issue #3845 diagnosis](https://github.com/larpcity/larp/issues/3845#issuecomment-7526634702) and [original #1436 diff](../patches/standalone/larpcity/larp/e108d24787e4010a8d94029b39a600fe348ec87e.patch) | Apply the [targeted compatibility patch](../patches/standalone/larpcity/larp/compat-e108d24787e4010a8d94029b39a600fe348ec87e/compat-e108d24787e4010a8d94029b39a600fe348ec87e.patch) after enhanced RR. Each guest depth slab contains a complete mip chain, including its own tail. Preserve cached block dimensions and optimized copies. Require fixed guest offsets, correct all-tail addressing and the safe full-backing path for partial streaming. The correction has no launcher or runtime switches. Historical snapshots retain the behavior of their recorded updater revisions. |

The [#3845 source attachment](https://github.com/larpcity/larp/issues/3845#issuecomment-7526808634) at base `a832093c05da0d8dd28c70ad0251b0569ab690c3` changes only `crates/larp-formats/src/texture.rs` after normalizing line endings and accounting for the omitted GitHub metadata. The compatibility patch matches its guest offsets for the complete 64×64×32, 16×16×64 and 128×128×64 RGBA8 mip chains. It keeps the pinned stack and adds a GPU-side streaming regression for the existing full-backing fallback.
| Historical RR | [RicerBoy commit](https://github.com/RicerBoy/DropItLikeItsHot/commit/5e7292bb73a159731933d811bf557787719bd534) | Superseded in the enhanced stack. Its archive and resolver remain available to pinned attempts that name it or predate the explicit RR pin. |

The no-legacy replay exposed the exact #759 preimage difference: the GPU crate has neither of the historical module declarations. The reviewed FP16 merge accepts that alternate frozen preimage and preserves the same unrelated shader-lowering and cache-identity changes.

[Runtime controls and rollback](Ray-Reconstruction.md)
