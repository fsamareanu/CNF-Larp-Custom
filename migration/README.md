# LARP custom migration

Upstream: https://github.com/larpcity/larp
Custom repository: https://github.com/fsamareanu/CNF-Larp-Custom

This directory is the canonical location for project-generated source ports, updater scripts and PR patch archives. Each active PR is archived as its numeric ID followed by .patch. The updater pins the corresponding reviewed revision, in its established merge order; the archives are reference diffs, not an additional patch application step. Do not apply them a second time. The 1013 archive includes its stacked predecessor, 1012.

Latest upstream main observed during this migration: 3a4c0c7829b8d07d7fb9cdcdf45763f685686468. This is not a tested build baseline. The updater fetches upstream main at execution time and stops on unfamiliar merge conflicts. The 20 PR heads are pinned to the previous integration set, including 1049 and 1552. The extra XMA carry port is intentionally excluded; PR 763 is retained.

## Rebuild on Windows

In Developer PowerShell for VS 2022, with Rust and Git installed:

    cd D:\work\larp-updater-source-custom
    git pull --ff-only
    .\migration\Rebuild.ps1 -PatchOnly
    .\migration\Rebuild.ps1

Rebuild.ps1 clones the custom repository if absent, otherwise fast-forward pulls it, then invokes the updater. It refuses to overwrite tracked changes or a non-Git nonempty directory. The updater separately fetches upstream into D:\work\larp-updater-source-custom\build. Use -BuildOnly to compile without deploying, or -RunTests to run workspace tests. Existing launch.ps1 is preserved.

## Maintenance policy

Refresh upstream and inspect the exact revision before editing. Keep numeric PR patch archives and pinned refs synchronized. Preserve all existing selected features unless explicitly instructed otherwise. Keep all custom project source and scripts under migration/ and commit changes to main in the custom repository. Never commit game data, binaries, local build output or diagnostics. The build folder is ignored.

The archived PR diffs describe their respective merge-base-to-head changes; for stacked PRs they can overlap. A patch archive is not evidence of a successful source integration or Windows build.
