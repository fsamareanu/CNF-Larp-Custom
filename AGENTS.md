# AGENTS.md — CNF-Larp-Custom

CNF-Larp-Custom maintains a reproducible LARP source stack, updater, and deployment workflow. Follow this file throughout the checkout and apply the relevant upstream instructions in nested source trees. Use the authorized branch and installation for the task. Read the [maintenance guide](docs/Maintenance.md), [build and deployment guide](docs/Build-and-Deployment.md), and any narrower instructions before changing their areas.

## Working rules

- Keep changes focused and verifiable. Check the working tree before editing, preserve unrelated work, and validate the normal entry point. Keep regressions reproducible and report what ran, what was skipped, and why.
- Commit and push validated project changes to the authorized branch. Verify the remote ref and report the commit SHA. Obtain authorization before merging into main or publishing a release. Never force-push or rewrite published tags or snapshots.
- Keep original source patches byte-identical and retain provenance, pinned revisions, and historical snapshots. Put patch-specific adaptations in a matching `compat-*` directory alongside each source patch. Keep shared PowerShell in `scripts/`, reference patches in `patches/`, docs in `docs/`, and tracked JSON in `configuration/`.
- Keep installed files, user state, credentials, logs, build products, and private or restricted files out of Git. When working upstream, follow its asset policy, including restrictions on archives, binaries, SDKs, and game material.

## Build, deployment, and analysis commands

| Request | Scope |
| --- | --- |
| Build the latest source | Discover performance candidates, audit and pin the approved integrations, replay them, compile, test, and publish. |
| Deploy the latest validated build | Deploy the specified or latest eligible published snapshot from verified local artifacts. |
| Build and deploy the latest source | Complete validation and publication, then deploy the resulting snapshot. |
| Rollback the latest deployment | Verify the current installation and saved receipt, then restore the previous executable and shaders with the supported rollback transaction. |
| Check for performance improvements | Research and record candidates for approval. This is a research-only request. |
| Analyze the latest gameplay log | Follow the [gameplay log workflow](docs/Gameplay-Analysis.md) and save a local report. Changes suggested by the analysis require separate authorization. |

- Use the supported entry points and safeguards in the build guide. Treat a build request as build-only unless deployment is authorized. Use the configured destination or an explicit user-supplied path. Verify published source and build identities and hash the retained, staged, installed, and rollback artifacts. Preserve launchers, settings, caches, game data, saves, and NVIDIA profiles. Follow explicit precompile instructions and launch only on request.
- Stream build, audit, test, publication, deployment, and rollback output to the central live log. Retain attempt and run logs with stage names, timestamps, exit codes, and durations. Publish the manifest and UTF-8 summary together with validated snapshots. Keep local receipts for deployment and rollback.

## Source integration and validation

- On fresh builds, research upstream, selected forks, and relevant PRs, releases, and feature branches. During the host transition, verify LARP on both GitHub and GTA Hub. Cross-reference PRs and issues using source evidence and host-qualified links. Follow the [dual-host verification procedure](docs/Maintenance.md#larp-upstream-host-transition). Record exact candidate revisions, current implementation, measured evidence, risks, and recommendations in the performance inventory. Continue with the approved feature set while new candidates await approval.
- Audit every selected integration against pinned upstream source. Check ancestry, patch IDs, squash/rebase equivalence, actual behavior, dependencies, settings, and regression coverage. Record the disposition and evidence. Ask before newly retiring an integration, and require functional parity before retiring it as redundant. Preserve missing behavior and custom adaptations in partial ports.
- Resolve conflicts with Git first, then use a verified prior resolution, three-way application, or a narrowly scoped source-aware adaptation. Preserve both supported behaviors and unrelated changes. Validate the resolved tree and retry the same pinned inputs. Record repairs and report any genuine blocker.
- Audit runtime controls whenever the stack changes. Compare the actual integrated source, previous validated build, and samples. Document defaults, accepted values, hardware requirements, and interactions. Keep default-on features implicit where practical and use commented diagnostics. Keep user-approved settings in their designated configuration and documentation.
- Verify PowerShell syntax after script changes. Run the locked native release build, workspace tests, and the supplemental D3D12/DXC suite with isolated test caches and both submission modes. Include targeted regressions for affected behavior and keep existing tests enabled. Confirm source commit/tree, executable and shader SHA-256 inventory, and both remote snapshot refs before reporting a validated build.

## Upstream contributor guidelines

These guidelines apply to integrated LARP source and upstream-facing contributions. Follow the upstream source of record for its current backlogs, labels, cache milestones, and submission rules. [larpcity/larp AGENTS.md](https://github.com/larpcity/larp/blob/fa29b64edab86746ee7b1dbbb99984b42e517077/AGENTS.md)

- Preserve native Windows pipeline blob identity across adapter, driver, and PIX modes. Run the existing cache isolation regression when changing identity or persistence. Classify shader and pipeline cache impact, and include new translation sources in the cache fingerprint according to upstream's source registration rules.
- Gate hardware- or platform-specific workarounds to the affected systems. Check shader changes on wave32 and wave64 where relevant, and validate graphics API behavior on the applicable backend. Keep Linux scripts and env files LF with the upstream shell checks and keep locales valid UTF-8 JSON.
- Search existing issues, PRs, and upstream backlogs before filing or proposing overlapping work. File focused reports with the exact revision, cache state, hardware, driver, OS or Proton version, runtime profile, overrides, and reproduction evidence. Follow upstream diagnostics and get authorization before posting user logs or comments.
- Propose one focused change tied to a project goal and a reproduction or measured hotspot. Record cache impact, new settings, hot-path cost, and overlapping work. Require relevant regression tests and before/after evidence for performance and graphics changes. Document the intended lifecycle of any new runtime switch. Distinguish measurements from estimates.
- Review related proposals together and preserve separate, bisectable changes. Read earlier reviews and check the exact head SHA before commenting. Cite concrete source lines and state any remaining hardware checks. Inspect fork changes to workflows, Cargo configuration and build scripts, and launchers before approving CI.
- Test release candidates on supported platforms before proposing a stable release and record coverage gaps. For confirmed regressions, favor a focused revert or restoring the verified prior deployment, subject to authorization.

## Where current project details live

- [Maintenance](docs/Maintenance.md) and tracked configuration hold the active integration order, approved ports and exclusions, and historical revisions.
- [Build and deployment](docs/Build-and-Deployment.md) holds platform commands, toolchain and paths, snapshot reproduction, and recovery.
- [Runtime configuration](docs/Runtime-Configuration.md) and the sample launcher hold setting details and reviewed profiles. Keep personal install paths and machine-specific values out of shared agent rules.
