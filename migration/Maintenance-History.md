# LARP maintenance history and reference procedures

Current requirements and command order are in [AGENTS.md](../AGENTS.md). The checkpoints below describe their original validation scope.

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
