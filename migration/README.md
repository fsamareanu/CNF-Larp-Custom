# LARP custom migration

Upstream: https://github.com/larpcity/larp
Custom repository: https://github.com/fsamareanu/CNF-Larp-Custom

This directory is the canonical location for project-generated source ports, updater scripts and PR patch archives. Each active PR is archived as <owner>-<repository>-PR<number>.patch (for example, larpcity-larp-PR1413.patch). Standalone commits without a PR number use <owner>-<repository>-commit-<full-sha>.patch. The updater fetches every selected PR's latest head on each run, in its established merge order; the archives are reference diffs, not an additional patch application step. Do not apply them a second time. The 1013 archive includes its stacked predecessor, 1012.

Latest upstream main observed during this migration: 3a4c0c7829b8d07d7fb9cdcdf45763f685686468. This is not a tested build baseline. The updater fetches upstream main at execution time and stops on unfamiliar merge conflicts. All 20 PR heads are fetched live, including 1049 and 1552. No fallback to older PR heads is allowed. The extra XMA carry port is intentionally excluded; PR 763 is retained.

## Rebuild on Windows

In Developer PowerShell for VS 2022, with Rust and Git installed:

    cd D:\work\larp-updater-source-custom
    git pull --ff-only
    .\migration\Rebuild.ps1 -PatchOnly
    .\migration\Rebuild.ps1

Rebuild.ps1 clones the custom repository if absent, otherwise fast-forward pulls it, then invokes the updater. It refuses to overwrite tracked changes or a non-Git nonempty directory. The updater separately fetches upstream into D:\work\larp-updater-source-custom\build. Use -BuildOnly to compile without deploying, or -RunTests to run workspace tests. Existing launch.ps1 is preserved.

## Maintenance policy

Refresh upstream and inspect the exact revision before editing. Keep owner/repository-qualified PR patch archives synchronized with reviewed PR revisions. Fetch refs/heads/main from https://github.com/larpcity/larp.git and every selected refs/pull/<number>/head on each rebuild; abort on fetch or unresolved merge failure. Log the exact revisions. Preserve all existing selected features unless explicitly instructed otherwise. Keep all custom project source and scripts under migration/ and commit changes to main in the custom repository. Never commit game data, binaries, local build output or diagnostics. The build folder is ignored.

The archived PR diffs describe their respective merge-base-to-head changes; for stacked PRs they can overlap. A patch archive is not evidence of a successful source integration or Windows build.

## Fork changes

The adapted RR patch is RicerBoy-DropItLikeItsHot-commit-5e7292bb73a159731933d811bf557787719bd534.patch. The five standalone fork commits are archived by full SHA. RicerBoy-DropItLikeItsHot-PR205.patch is the upstream HDR overlay caching diff; the updater fetches its current PR head and ports its functional hunks and adapted regression test. A changed PR head stops the build for review. Review the fork's current release and feature branches during each maintenance run; automatic exhaustive fork discovery during local rebuild is not implemented yet.

## Additional selected ports

After PR #205 apply HDR10 PQ (c1b903f), PR #197 (direct mip normalization), PR #108 (opt-in LARP_COLOUR_FIRST=1), and conservative compute retry/indirect guard (9621280). Original diffs are archived with owner/repository-qualified names; adapted patch files live in ports/. PR #197 and #108 heads are fetched live and checked against reviewed revisions. The 9621280 port excludes unrelated CLI, DRED and host capability-reporting changes. Full integration/compilation is pending. PRs #107, #110, #114 and #172 are not active.
