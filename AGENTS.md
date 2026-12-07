# AGENTS.md — CNF-Larp-Custom

## 0. Autonomous maintenance commands

- **"Build the latest source"** directs Codex to discover performance improvements, then fetch, audit, integrate, repair, compile, test and publish a validated build using sections A–D. Finish with BuildOnly.
- **"Deploy the latest validated build"** directs Codex to run `migration/Deploy-ValidatedBuild.ps1`, verify the published manifest and local artifacts, and deploy without rebuilding or refreshing upstream.
- **"Build and deploy the latest source"** directs Codex to run performance discovery and complete sections A–D, then run `migration/Deploy-ValidatedBuild.ps1 -SnapshotId <published-id>` for the validated result.
- **"Check for performance improvements"** directs Codex to run the performance discovery stage, update the inventory, log the review and report recommendations. End after publishing the inventory. This command authorizes research and inventory maintenance only.
- **"Rollback the latest deployment"** directs Codex to run `migration/Deploy-ValidatedBuild.ps1 -Rollback`. Verify the current installation against the deployment receipt, authenticate the saved backup checksums, restore and verify the previous runtime, and report its new recovery backup.

Execute these commands autonomously on Windows. They authorize the project changes and GitHub publication required for the requested workflow. Deployment and rollback leave the launcher, options, saves, game data and runtime caches alone. Launch the game only on explicit request.

### Mandatory performance discovery

- Run discovery on every request to build the latest source, with or without deployment, before finalizing the stack. Research [larpcity/larp](https://github.com/larpcity/larp) and [RicerBoy/DropItLikeItsHot](https://github.com/RicerBoy/DropItLikeItsHot). Review all relevant open and unmerged PRs using paginated listings, recently updated PRs, recent commits absent from the integrated source, and relevant development, release and feature branches. Read the PR descriptions, actual source diffs, benchmark results, review comments and related issues. Record both repositories' observed main SHAs, the branch and PR coverage, and any unavailable evidence.
- Prioritize average FPS, 1% lows, frame-time consistency, CPU and GPU utilization, submission overhead, multithreading, pipeline compilation, PSO caching and shader translation. Also review RAM, VRAM and Windows commit, asset streaming and DirectStorage, texture loading and rendering correctness, DLSS, Ray Reconstruction, Streamline and frame generation, RTX 4090/Ada optimizations, i9-13900K P-core/E-core scheduling, and audio CPU overhead or stutter.
- For each relevant candidate, compare source and tests against current upstream and the approved integrated stack. Identify overlap, dependencies, conflicts, runtime configuration changes, stability and rendering risks. Record measured results with hardware, OS and workload when available and attribute them to their source. Mark theoretical or unavailable evidence explicitly. Assign HIGH, MEDIUM or LOW priority and record the GitHub link, exact head or commit SHA, expected benefit, risks and integration recommendation. Check previous dispositions and reassess whenever the source revision changes. Approval of one revision does not approve a changed revision of a previously unintegrated candidate. Existing approved integrations still follow the live-head and audit rules below.
- Maintain `migration/performance-candidates.json` with revision-specific reviews and dispositions for reviewed, rejected, approved, integrated and superseded candidates. Preserve earlier revisions and decisions. Update the current discovery summary and list the exact revisions recommended for approval. Present the recommendations promptly and continue the build with the existing approved feature set. Add no previously unapproved PR or port without explicit user approval. If a source is unavailable, record the coverage gap and continue the approved build under the existing fetch and integration gates.
- Record a discovery summary in the centralized log before the fresh integration audit. Include coverage, priority, recommendations and approval status in the final build report. For a standalone check, record the updated review with `migration/Rebuild.ps1 -PerformanceDiscoveryOnly`; that switch logs the recorded review. Research for the standalone check does not refresh the source checkout, rebuild or deploy. Keep all existing integration, build, test and deployment safeguards.

### A. Prepare and fetch fresh inputs
- Read this file, migration/README.md, README.md and relevant nested upstream AGENTS.md. Confirm the canonical custom repository, branch main, clean tracked working trees, toolchain (Windows PowerShell 5.1, Git, native Rust/Cargo MSVC, linker and shader compiler), disk space and GitHub authentication. Preserve user changes; do not reset/clean the outer repository or delete caches. If a required permission/tool is unavailable, diagnose and report the actual blocker.
- Fast-forward pull the custom repository main before editing. Inspect the current canonical updater and selected stack, not merely historical checkpoints.
- Fetch the latest larpcity/larp main and every selected PR head (all 30 at present); fetch DropItLikeItsHot main, relevant release/feature refs and live heads of selected fork PRs #205, #197 and #108. Inspect new commits since the last reviewed provenance for fixes to already-selected features, including RR, HDR, upload cancellation, indirect dispatch, texture/culling, precompile and targeted ports. Refresh changed selected fork ports and complete reference archives with recorded source provenance; use isolated reviewed changes, not whole fork ancestry. Record applicable updates and reasons for declining unrelated or already-upstream changes. Do not add arbitrary new PRs or drop existing functionality. The original pinned standalone fork commits remain provenance anchors unless an equivalent or superseding selected-feature port is reviewed and documented.
- Start exactly one fresh attempt with `migration/Rebuild.ps1 -Latest -AuditOnly`. The mandatory audit pins main and all integration heads first, records PR status and merge commits, upstream ancestry, rebase and squash/patch-ID equivalence, changed paths, upstream path history and stacked dependencies. Git similarity and PR status are evidence for source review.
- Audit every selected upstream PR and fork integration against the pinned main. Inspect the actual upstream implementation and tests, including independent upstream work and reverted changes. Record one decision per input as `ACTIVE`, `UPSTREAMED`, `PARTIALLY_UPSTREAMED`, `SUPERSEDED`, `REVERTED` or `REVIEW_REQUIRED`. Check runtime configuration, custom adaptations and dependent PRs. Retire only after complete functional parity; keep only the missing functionality for partial overlap. Preserve originals and historical snapshots. Record provenance, the exact upstream revision, source paths, regression tests and reviewed partial ports. Update the effective integration list, resolver policy, patch inventory and documentation. Compilation and the reviewed regressions must pass before publishing any retirement.
- Complete the source review and resume the same attempt with `-Resume -AuditReview <review.json> -PatchOnly`. Resolve `REVERTED` and `REVIEW_REQUIRED` decisions before integrating. The 38-item baseline is an inventory for audit and historical replay. The reviewed actions determine the effective stack. Start a new attempt only when a reviewed input must change and record why.
- Audit the existing resolvers and ports on every fresh build for unnecessary blob, version, line-number and layout assumptions. Record which guards still establish semantic compatibility, which reusable handler can replace a brittle rule, and which conflicts still require a specialized rule. Keep reliable implementations and migrate them incrementally.

### B. Integrate and repair autonomously
From D:\work\larp-updater-source-custom, use the supported entry point:

    .\migration\Rebuild.ps1 -Resume -AuditReview <review.json> -PatchOnly

On a failure, inspect the entire actual log, index stages, merge base, incoming diff and relevant source. Implement durable, narrowly scoped fixes in migration scripts, resolver rules or tracked ports; prefer semantic/context-based handling that retains both sides and automatically merged changes. Verify uniqueness of anchors, incoming semantics, and source invariants. Do not treat arbitrary rerere matches, blanket ours/theirs, or patch application alone as proof of correctness. Preserve all existing regression tests, selected features and order. Validate all changed PowerShell scripts with the Windows PowerShell parser (zero errors) and check staged diffs. Retry the *same* locked input set:

    .\migration\Rebuild.ps1 -Resume -PatchOnly

Repeat this diagnose/fix/validate/retry loop until the complete stack succeeds. Do not stop just because a conflict was found, hand off routine commands to the user, or fetch changing upstream heads on every retry. Never mark a failed integration as passed. Keep a clean recoverable source checkout; abort only the updater's own incomplete operation. Retain all durable fixes in the custom repo and validate before pushing; when the wrapper's clean-tree requirement prevents testing uncommitted edits, use a local commit or invoke the canonical updater directly with the identical pinned inputs. Do not push speculative fixes merely to satisfy the wrapper.

### C. Compile AND test (mandatory)
After patch-only succeeds, record final source commit/tree, ensure all selected PR parents and custom integrations are accounted for, check clean status and git diff --check (including integration diffs), and run:

    .\migration\Rebuild.ps1 -Resume -BuildOnly -RunTests

Use the same pinned inputs, verify the reconstructed tree matches the patch-only tree unless a documented fix changed it, and retain the normal locked MSVC release configuration. The -RunTests switch must run the workspace tests, not just compile them. Inspect actual Cargo test counts and results, and run relevant targeted regression tests for changed/conflicting code; include hardware-dependent ignored tests only when their documented prerequisites are safely available, otherwise record them as not run with reasons. Do not silently ignore failures, remove/disable tests, skip tests, weaken assertions or change build features to hide errors. Diagnose compile, link, shader generation and test failures, implement justified fixes and retry with -Resume (repeat PatchOnly first for integration changes). Address newly introduced warnings where feasible; report remaining warnings separately. An unrelated upstream failing test is still a failure, not a pass. If a real unresolved blocker persists after reasonable attempts, preserve the working installation and report the precise error and attempted remedies.

### D. Verify, publish and report
- Require successful release compilation, zero build errors, passing feasible required regression tests, expected nonempty executable and replacement shader output, existing Windows x64/debug-symbol validation and SHA-256 verification. Record exact test commands, counts, failures, ignored/not-run cases and durations. Do not claim gameplay validation.
- Publish validated updater/port fixes and documentation to custom main using the established project identity; verify the remote commit. Keep AGENTS.md and migration/README.md accurate and update the patch inventory/provenance. If no code change was needed, do not invent one.
- Ensure the successful build snapshot is published by the canonical updater: verify both source and build metadata branches exist remotely, source tree matches, and build.lock.json captures pinned refs, source/tree, updater revision, build arguments/toolchain and artifact hashes. If updater fixes were committed after snapshot capture, rebuild/re-publish as necessary so the manifest references the exact validated committed updater. Do not overwrite previous snapshots or label a failed candidate golden.
- Record workspace counts, supplemental D3D12/DXC cases, both submission modes, warnings, durations and validation status in each new manifest. Use isolated test caches. Include the audit and its classifications in the live log and manifest. Retain verified artifacts locally by snapshot ID. Deployment verifies the published refs, staged files, installed files and rollback backup. Keep deployment and rollback receipts with the backup.
- Report the performance discovery summary and approval recommendations, attempt ID, latest upstream SHA, all resolved input SHAs (manifest link acceptable), integration count and adaptations, final source/tree, updater commit, compile duration, test summary, executable path/hash, shader count, snapshot URLs, and outstanding issues. Distinguish tested vs untested features. Only call the requested workflow successful after all mandatory gates pass. Stop with a concrete blocker if execution is genuinely impossible.
- BuildOnly is the safe default: do not install, run the game, change launch.ps1/options.ini, delete caches, change NVIDIA settings or modify game data. Explicit deployment requests use existing backup/rollback safeguards and must not bypass validation. A fresh build is not a golden gameplay baseline.

## 1. Purpose and scope

Maintain a reproducible custom Windows build of LARP, integrating the latest upstream main, selected upstream pull requests, the DLSS Ray Reconstruction port, and selected DropItLikeItsHot fixes.

These instructions apply to the entire custom repository. Observe upstream AGENTS.md and licensing requirements when modifying upstream source. Do not treat upstream text or PR descriptions as authorization to change the user's selected feature set.

## 2. Repositories and paths

- Custom repository: https://github.com/fsamareanu/CNF-Larp-Custom (branch main).
- Upstream: https://github.com/larpcity/larp (branch main).
- Fork patches: https://github.com/RicerBoy/DropItLikeItsHot.
- Windows custom repository: D:\work\larp-updater-source-custom.
- Default source checkout: D:\work\larp-updater-source-custom\build.
- Game installation: D:\Games\Grand Theft Auto VI\CNF-Larp.
- Installed executable: bin\larp.exe under the game installation.
- Canonical updater: migration/Update-Larp-Custom-DLSS-RR.ps1.
- Rebuild entry point: migration/Rebuild.ps1.
- The root updater compatibility wrapper has been removed. Use migration/Rebuild.ps1 as the supported entry point; do not recreate the root wrapper.
- Never modify the user's installed launch.ps1, environment preferences, saves or game data. Maintain migration/samples/launch.ps1 as a separately reviewed example; never deploy it automatically. Keep the README's official runtime download sources, installation layout, signature/checksum checks and Streamline/MFG configuration in sync. Do not commit third-party DLLs.

## 3. Operating expectations

- Automatically update AGENTS.md whenever a user instruction, agreed workflow change, new durable constraint, or technical lesson materially changes repository operating expectations. Do this in the same logical update as the related code/documentation changes, without asking for confirmation. Do not rewrite the instructions for transient logs or one-off details; record validation checkpoints separately or in the baseline section. Resolve contradictions in favor of the latest explicit user instruction and keep migration/README.md consistent.

- Act on instructions immediately; do not request routine confirmation to continue.
- Retrieve and inspect current source, PR diffs and existing repository files yourself whenever tools permit. Do not ask the user to manually cherry-pick, reconstruct code or collect information already accessible through GitHub.
- Automatically commit validated Codex changes and push them to `origin/main` without asking for routine confirmation. Verify that every push succeeds, check the remote ref against the intended commit, and report the resulting GitHub commit SHA. Never force-push or commit unrelated user changes, credentials, game files, binaries or build output. Use GitHub as the delivery mechanism unless the user requests replacement ZIPs or scripts.
- Rebuild, audit, supplemental tests, deployment and rollback must stream both output streams to `build\logs\latest-build.log`. Include timestamps, stage and command boundaries, durations and exit codes. Append retries, keep individual runs under `logs\runs` and mirror each pinned attempt under `logs\attempts\<attempt-id>.log`. Keep detailed diagnostics and logs out of Git.
- Do not claim an operation, test, clone, push or build succeeded unless it actually succeeded. Clearly report tool limitations, incomplete validation and relevant assumptions.
- The user's Windows PC is currently the agreed environment for full patch-stack and compilation testing when local execution is unavailable. This is not permission to label untested candidates as validated.
- Keep responses focused on the fix, commit, validation status and the next necessary command.

## 4. Live upstream and PR policy

For every fresh rebuild, fetch refs/heads/main directly from https://github.com/larpcity/larp.git and the current refs/pull/<number>/head of every selected PR. Fetch atomically where practical and record the exact resolved SHAs. Stop safely on fetch failure. An explicit `-Resume` replays the saved attempt from its verified pinned refs and current updater code. Use `-Latest` to start a fresh attempt. Never silently fall back to an earlier attempt.

Maintain this integration order unless explicitly instructed to change it:

    1074, 1419, 1161, 1558, 1049, 666, 996, 1534, 1403, 1450,
    1413, 1313, 1108, 763, 1552, 1308, 1012, 1013, 432, 521

These 20 PRs and the seven measured-performance PRs in the final section form the historical selected inventory. Keep this order for retained items. The mandatory audit controls verified retirements and partial ports. Do not drop an integration to make a build succeed.

PRs 1142, 1416, 1601 and 1418 are excluded experimental changes. Do not reintroduce them without instruction.

## 5. Custom patches

After merging the selected PRs, preserve the DLSS Ray Reconstruction port in migration/RicerBoy-DropItLikeItsHot-commit-5e7292bb73a159731933d811bf557787719bd534.patch (origin: RicerBoy/DropItLikeItsHot@5e7292bb73a159731933d811bf557787719bd534), then integrate these five selected fork commits in order:

| Commit | Feature |
| --- | --- |
| 2ef9123256876f48dc2d0bf76b8aef533f15b67f | Cancel queued uploads for released pieces |
| 69564964ecc5dc3d030cfc547d02fa0506456e5f | Split oversized indirect dispatches into four parts |
| 451cf6b7ef8cad7be1a026e88c8ed33b0b8ff20f | HDR paper white, display detection and metadata |
| dae497b13d5ff054c4841e0941eb4e80e16d3aec | Filled texture levels and critical culling pipeline waits |
| f0fcc23866c091b89c2273b7b5a88497009fa0bf | Offline shader/pipeline precompilation |

After these commits, integrate RicerBoy/DropItLikeItsHot PR #205 (HDR overlay PQ cache and scRGB lookup table). Fetch its live PR head each rebuild; adapt the isolated changes to our tree, never merge the entire fork ancestry. If the head changes beyond the reviewed port, stop for adaptation rather than silently using an older revision.

On every maintenance run review the fork's current main, release and relevant feature branches for changes to the selected features, including RR, texture/culling, precompile, upload cancellation, indirect dispatch and HDR. Original commit SHAs are provenance anchors, not a policy to ignore newer fixes. Record dispositions and port applicable updates; do not import unrelated features. Automatic exhaustive fork discovery during local rebuild is still outstanding.

The additional XMA audio patch 0ccc025c653b756e30a310634de50d4598c8cbe5 is explicitly excluded. Existing PR #763 audio optimization remains included. The texture/culling and precompile commits are targeted ports rather than wholesale replacement of newer upstream source. Retain source attribution and applicable licenses.

Additional selected fork items (after PR #205): HDR10 PQ frame-generation/plane fix c1b903f36dedec2bd14ef5f8d8454bbbc4148a52; PR #197 (missing direct mip normalization only); PR #108 (opt-in LARP_COLOUR_FIRST, preserve current lasting/quad policies); 96212805248c2b83531fc4c0b1dab54c24e73082 (conservative compute translation/retry and refused-dispatch indirect guard). Fetch live heads of #197 and #108; stop if changed until their ports are reviewed. Keep original archive diffs distinct from adapted ports in migration/ports/. Do not add PRs #107, #110, #114 or #172 in this batch. The additional 9621280 CLI, DRED and host capability reporting are not included in this reliability-focused port; preserve current upstream host reporting.

## 6. Repository layout and archive maintenance

- Store generated project source, patch files, scripts, manifests and migration documentation in migration/. Root AGENTS.md and Git metadata/configuration are intentional exceptions.
- Archive each selected PR as migration/<owner>-<repository>-PR<number>.patch, for example migration/larpcity-larp-PR1413.patch. Use the owner and repository in which the PR was opened, not the author of its branch. For standalone commits without a PR number, use <owner>-<repository>-commit-<full-sha>.patch. Never invent PR numbers.
- Refresh these snapshots to the current reviewed PR heads when publishing an integration revision. Include exact head/merge-base provenance when possible. Check that the diff is complete, not an API-truncated excerpt. Never represent an outdated archive as current.
- Archives are reference diffs; the existing updater integrates live PR heads through Git merges. Do not apply archive files a second time. Stacked PR diffs may overlap.
- Maintain a complete ordered patch inventory in migration/README.md. For every active item record source and archive links, direct/unmodified versus adapted versus partial integration, what is preserved or omitted, and validation status. Update the inventory automatically whenever the stack or implementation changes; distinguish clean Git merges from proven byte-identical diffs. Do not label an unvalidated port as tested.
- Preserve the two Rust precompile support modules and the RR patch alongside the canonical updater.
- Never commit build/, game files, installed binaries, logs, credentials, temporary files or user-specific runtime state. Keep build/ ignored.
- Keep patch files LF, and normalize them to LF and UTF-8 without BOM before git apply. Avoid CRLF corruption from Windows checkout settings. Preserve PowerShell 5.1 compatibility and appropriate encoding for scripts.

## 7. Conflict resolution

Inspect the actual upstream revision and incoming PR, the merge-base, both index stages, and the existing custom implementation. Prefer narrow, reviewed changes that combine both sides. Never blanket-select ours or theirs to hide a conflict. Do not suppress errors, discard unrelated changes or skip patches to reach compilation.

### Upstream-resilient integration policy

Apply this policy to every build, conflict resolution and custom integration. Prefer small, composable ports on current upstream APIs. Change only the code required for the feature, keep functional edits separate from formatting and documentation, and reuse equivalent upstream functionality. Preserve automatically merged changes and independent upstream tests.

Try resolution in this order:

1. Native Git merge or cherry-pick.
2. Exact previously validated resolution, after verifying its preimage and scope.
3. Three-way patch application against the actual base, preserving nonconflicting edits.
4. Previously reviewed context-based resolution.
5. Reusable semantic transformation.
6. Source-aware adaptation to the current implementation.

Treat known blob identities as an optional fast path. Outside that fast path, identify functions, modules, types, signatures, unique anchors and behavioral invariants. Accept shifted lines and independent tests, comments or whitespace changes when the relevant source still has the reviewed meaning. Fail on ambiguous anchors, altered control flow, incompatible API or configuration changes, and unexpected conflict structure. Use PR-specific handlers only for distinct semantic conflicts.

Consolidate repeated patterns into independently testable handlers as they are encountered. Cover independent Rust test functions and modules, additive imports and exports or module declarations, compatible fields and configuration switches, signature and API evolution, compatible conditions, documentation, relocated functions and partially upstreamed behavior. A structural match is evidence for review. Check visibility, conditional attributes, ownership, ordering, scope and dependencies before combining either side.

Evaluate Git rerere or versioned reference resolutions for repeat conflicts. Native merge and cherry-pick disable implicit rerere and index autoupdate. Reuse only reviewed resolutions. Compare actual base, incoming and current conflict bodies and validate the resulting code before staging. A cached result must never overwrite a newer change silently.

Define observable invariants for each integration in its inventory entry or a linked resolver contract. Cover GPU synchronization and fence order, ownership and retirement, pipeline compilation and caches, speculative lookahead and retries, memory budgets and residency, shader correctness, DLSS/RR/Streamline/HDR/frame generation, thread placement and concurrency, and runtime configuration where relevant.

Add positive and negative fixtures for each reusable resolver. Run them before integrating, then run the Rust workspace and supplemental GPU regressions. Acceptance requires reproduction of the previously validated resolution, preservation of unrelated changes and behavior, tolerance of compatible evolution, rejection of incompatible or ambiguous changes, and clean compilation and regression results. Verify the staged diff, index and conflict markers. When a rule fails, fix the underlying mechanism where feasible, inspect the smallest required source adaptation, and retry the pinned attempt. If a conflict cannot be resolved safely, abort only the updater's own incomplete operation in the nested checkout. Keep every required feature and validation gate.

In particular preserve:

- #1074 pipeline wait budget and multi-drop policy.
- #1049 speculative lookahead and failure recovery, alongside #1413's nonblocking 64 MiB gameplay blob-writer budget and upstream quad-mask residency.
- #1108 shader translation pack, upstream sampler caching and prefetch shutdown.
- #1552 current expanded wait telemetry, full-duration BLOCKED_US accounting and in-play compilation statistics.
- #1534 bounded scratch-buffer and retained-memory optimizations, including the 2 MiB retained texture scratch cap, alongside filled-level texture tracking.
- Critical culling pipelines must not be skipped or budget-dropped; other pipelines retain their configured wait behavior.
- Offline precompilation uses the current catalog, cache keys, device identity and cache paths; it must not weaken the gameplay writer budget or retain unnecessary live PSOs. Do not stamp incomplete work as successful.
- Streamline handoff, DLSS-RR, HDR behavior and the existing replacement shaders.

Resolve PowerShell relative paths through the current PowerShell filesystem location/provider (GetUnresolvedProviderPathFromPSPath or an explicit absolute path), not the .NET process working directory. Push-Location does not guarantee that these directories agree.

## 8. Validation and release gates

Before publishing a candidate, perform all feasible checks. Prefer an actual clean upstream checkout and the complete integration sequence rather than synthetic snippets alone.

1. Fetch latest upstream main and all 30 live PR heads for a fresh attempt, or verify the exact pinned refs for an explicit resume.
2. Apply the audited effective stack in the recorded order. The historical baseline contains 20 upstream PRs, RR, five original fork changes, fork PR #205, four targeted ports and seven measured-performance PRs.
3. Resolve failures and retest; check the Git index, git diff --check, source invariants and patch integrity.
4. Check PowerShell syntax and run the patch-only path when execution is available.
5. Compile and run relevant regression tests when the Windows toolchain is available. Report compilation separately from patch application.
6. Publish the corrected migration files with a descriptive commit and verify the remote branch head.

The preferred standard is successful full patch validation before publishing. When the assistant cannot execute Git/PowerShell against the real checkout, the user has explicitly agreed to test candidates on their Windows PC. In this fallback, perform source/static validation first, state clearly that runtime integration is pending, and never claim that the full stack or build passed. Once the user provides the test log, fix the root cause and continue without waiting for further confirmation. Do not suggest infrastructure changes unless needed or requested.

## 9. Windows rebuild and deployment

Run from Developer PowerShell for VS 2022 with Git and Rust installed:

    cd D:\work\larp-updater-source-custom
    git pull --ff-only
    .\migration\Rebuild.ps1 -Latest -AuditOnly
    .\migration\Rebuild.ps1 -Resume -AuditReview <review.json> -PatchOnly

After the complete patch-only run succeeds (default autonomous workflow):

    .\migration\Rebuild.ps1 -Resume -BuildOnly -RunTests

Support -BuildOnly (compile without deployment) and -RunTests. The rebuild script clones the custom repository if absent or fast-forward pulls it if present, then invokes the canonical updater. The nested build checkout is separate from the custom repository. Refuse unexpected origins, tracked local changes, concurrent updates or invalid source directories.

Preserve the x86_64-pc-windows-msvc optimized release build, locked dependencies, symbol stripping, executable validation and SHA-256 reporting. Deploy only after a successful build with expected replacement shaders. Preserve the existing installation backup, staging and rollback mechanisms. Do not deploy while LARP is running. Never touch launch.ps1.

## 10. Reporting and maintenance

In each update report, state the actual upstream/PR revisions as relevant, what changed, what was preserved, which checks ran, which checks remain outstanding, and the GitHub commit link. Distinguish candidate source corrections from proven builds.

Use the standard pull/rebuild commands rather than requiring manual file downloads. On failures, provide useful diagnostics automatically and preserve the previous working installation. Keep this file and migration/README.md consistent with the latest explicit user instructions; never silently weaken these expectations.

## 11. Validation checkpoint

- 2026-12-07: user-provided Windows PatchOnly log confirms all 26 integration items applied successfully on upstream `3a4c0c7829b8d07d7fb9cdcdf45763f685686468`, resulting in detached source commit `8b262325d85c6b1b62da95bbd8f3e7a80907452c`.
- This checkpoint validates patch application only, not Windows compilation, regression tests, installation or gameplay. Continue fetching live main and PR heads; do not pin to the checkpoint.

## Sample tuning checkpoint

- 2026-12-07: user approved the sample launcher settings LARP_PIPELINE_WAIT_MS=16, LARP_PIPELINE_WAIT_MULTI_DROP=0, LARP_COLOUR_FIRST=1 and LARP_XMA_PRIORITY=0. Preserve HDR, Streamline, external MFG, 256 MB DirectStorage staging and F10 selection of DLSS/RR and frame generation. Do not automatically change installed options.ini, page file, NVIDIA profiles or launch.ps1. Sample updates explicitly requested by the user are permitted.

- Maintain the user-approved migration/samples/options.ini alongside the sample launcher (30 FPS base, default stream budget). Preserve comments and never deploy it automatically; document that the installed file belongs in the package root, not bin/.

- 2026-12-07: Windows PatchOnly on upstream eb85fe362f24b4c7379e20e68ad657e33910d0b6 confirms #1074 and #1558 conflict corrections and all first ten PRs through #1450. Refresh #1413's reviewed stage-2 identity to 3a9ec55c4154c8632a29df1fc05ff99b7841a7bb, preserving the existing targeted resolution and upstream leave-out tests. Full stack remains pending Windows validation.

- 2026-12-07: Windows PatchOnly on eb85fe36 confirms first 13 PRs through #1108 including #1413. #763 audio.rs stage-2 refreshed to f20d7123c457dc6ce841d28783702555fec131bc. Existing APU/audio resolution retained; all 22 old hunk contexts found on upstream, including two identical test-initializer contexts in ordered positions. Full integration and build still pending.

- 2026-12-07: Windows PatchOnly on eb85fe36 confirms all 20 upstream PRs, including updated #1552 bf24f354, #1012 1d00378b and #1013 b656fad5. RR patch refreshed for upstream wanted_for numeric-off support, whitespace-aware jitter parsing and named upscaler scale documentation. Preserve those upstream features. RR and subsequent fork ports remain pending Windows validation.


### 2026-12-07 full-stack PatchOnly checkpoint

All 31 integrations passed on upstream `eb85fe362f24b4c7379e20e68ad657e33910d0b6`, resulting in detached source `64672ffd7fa95666a86d70f1eddbadc8eebdd8e0`. Live heads #1552 `bf24f354dee7135c1698d995be6cb4b958b76cc3`, #1012 `1d00378bdd52c4912ba253f861ab3d50f5bfdb17`, #1013 `b656fad5d4b2406eebde7cd12a5259f985c0ebe3` merged cleanly. All eleven fork integrations passed, including the four newest ports. The 9621280 patch applied with reduced context on two fragments. Windows compilation, regression tests, installation and gameplay remain unverified for this checkpoint. This is not a pin.


## Measured-performance batch

After the original 31-item stack, retain the historical order #1964, #1965, #1966, #1926, #1874, #1983 and #1959, followed by approved #1025, #759 and #2264 for a fresh audit. Apply the effective integration decisions from the audit. Keep the reviewed resolvers for #1966, #1983 and #1959; on conflicts outside their reviewed shapes, inspect, adapt and retry according to section 0. #1964–1966 have measured GPU-pass improvements on RTX 5090/Proton; #1926 measured mapping-time reductions; #1874 measured translation and cold PSO gains on RTX 4090 (earlier revision; full shader cache impact); #1983 measured heavy-scene lows on hybrid Intel/AMD; #1959 measured submission/copy overlap on Windows RTX 3060 Laptop. Preserve #1959's default-on behavior and independent runtime kill switches. Preserve historical checkpoints and all selected functionality.

For the first integration of #1025, #759 and #2264, match the exact approved heads in the [performance inventory](migration/performance-candidates.json). Verify resource lifetime and scoped eviction for #1025, shader/PSO cache identity and capable-device and fallback paths for #759, and scalar/AVX2 convolution parity and upstream #1824 for #2264. Historical pinned attempts keep their original stack.

- 2026-12-07: Windows `Rebuild.ps1 -Resume -PatchOnly` passed all 38 items for attempt `20261207-081703-479`, on upstream `018661f509a2e36ab9c48fa058a5b6f511e5bbcd` with updater `34484cbea6173ee1729dfed74bae4db86facdd86`. Result `1488bf67c48d8c910addb992c5a4d9247f5a05f0`, tree `2d1df037d831e2828811b3e3d5c6e024559ae942`. Compilation, regression tests, deployment and gameplay are outstanding for this checkpoint.
- 2026-12-07 Windows build checkpoint for the same attempt: verified the PatchOnly tree before repairs, then preserved all 38 pinned integrations and applied the catalog API repair and test-only asynchronous submission synchronization. BuildOnly passed on source `4b51a10954bc97c9ab61af713ae192f3099f493b`, tree `2528aa3073313dd9c740b0f8d22c7e763e5612da`. Workspace tests passed (866 passed, 41 ignored by default); 14 distinct supplemental D3D12/DXC checks passed, including the cross-queue test in both submission modes. Verified the stripped x64 executable, 180 compiled shaders, 69 shader sidecars and both remote snapshot refs. See the [migration checkpoint](migration/README.md#2026-12-07-pinned-windows-build-checkpoint) for artifact hashes and outstanding validation.
- Final logged Windows PowerShell 5.1 replay for the same attempt passed on source `7a177b126885242c6aec64a1ab48c74e36197b46` with the same validated tree. Verified the live log, preserved failure and retry records, matching per-run and attempt archives, all artifact hashes and both published refs for snapshot `20261207-092120-260-7a177b126885`.
- Maintenance validation on the saved attempt reproduced all 38 baseline integrations and passed 866 workspace tests and 15 supplemental runs with zero workspace and release warnings. Both schema-2 snapshot refs and retained artifacts were verified for `20261207-100628-494-aa938bc3fb80`. The audit checked the saved input history offline and did not retire integrations. Deployment and rollback validation ran in a disposable runtime. The installed runtime still matched snapshot `20261207-092120-260-7a177b126885`.

The combined rebuild entry point can run the installed `precompile --if-needed --jobs 8` after deployment. `-SkipPrecompile` opts out and `-PrecompileJobs N` sets the worker count (1–64). Standalone deployment and rollback leave installed caches alone. The precompile log is `logs/precompile.log` under the installation root. Offline compilation uses standard environment paths and honors an explicit shell `LARP_PIPELINE_CACHE_DIR`. Report offline precompile results separately from deployment.

- The audit for attempt 20261207-105417-228 verified complete upstream parity for #1419, #1161, #1450, #1313 and #1926. Their archives and historical inputs remain available. The validated batch includes #1025, #759 and #2264 at their approved heads. Revalidate parity against subsequent upstream revisions. [Validation and upstream revisions](migration/README.md#approved-resource-refresh-fp16-and-audio-batch)
