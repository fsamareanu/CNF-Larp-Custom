# Build, verify, and deploy CNF-Larp-Custom

A curated, source-built LARP distribution based on the latest fetched `main` (HEAD) of [larpcity/larp](https://github.com/larpcity/larp), with selected upstream pull requests and cherry-picked fixes from [RicerBoy/DropItLikeItsHot](https://github.com/RicerBoy/DropItLikeItsHot).

This is an independent integration project, not a separate emulator written from scratch, an official LARP release, or a wholesale copy of the DropItLikeItsHot fork. The repository holds the migration/build automation, reviewed patches, targeted source ports and sample configuration used to reconstruct a custom LARP build from upstream source.

## Goals

- Follow upstream LARP development while retaining a curated set of improvements.
- Improve native FPS, frame pacing, shader compilation and CPU/GPU utilization.
- Reduce avoidable memory retention, texture-streaming defects and compilation stutter.
- Preserve DLSS, Streamline frame generation, Ray Reconstruction and HDR functionality.
- Make the custom build repeatable for a given set of upstream revisions, with explicit conflict handling and rollback of failed deployments.

Performance improvements are candidates, not guaranteed gains. The sample configuration is oriented toward a Windows NVIDIA RTX 4090 system; other hardware may require different settings.

The selected DropItLikeItsHot 1.2.3 ports and their reproducible source revisions are documented in the [release integration review](DILIH-v1.2.3.md).

The preview sample leaves the DXIL translation cache at its uncapped default. See the [configuration reference](Runtime-Configuration.md#integrated-performance-changes) for the 512 MiB comparison and what the budget counts.

## How the source stack is assembled

For `1.3.0-4`, use the [minimal source replay](Larp-1.3.0-4-Review.md#reproduce-the-source). It applies an explicit allowlist on the pinned upstream commit. The older updater workflow below remains available for its historical stack.

Each rebuild fetches the current upstream main and selected PR heads. The generated source checkout is separate from this repository and is reconstructed rather than maintained as a permanent divergent source branch.

1. Check out the latest fetched `larpcity/larp` main commit.
2. Merge the original selected upstream PRs.
3. Apply the attempt’s Ray Reconstruction port in its recorded order. The enhanced port runs after the selected stack.
4. Cherry-pick or adapt the selected DropItLikeItsHot commits and PR changes.
5. Merge the additional upstream performance PRs.
6. Build the Windows x64 release executable and replacement shaders, unless patch-only mode was requested.

Known merge conflicts are resolved by reviewed handlers. Unexpected conflicts stop the process before build or deployment instead of silently dropping patches. Some fork changes are deliberately ported rather than merged wholesale, so that unrelated fork history and incompatible implementations are not imported.

### Repository layout

| Directory | Contents |
| --- | --- |
| [scripts](../scripts/) | Build, deployment, backup, resolver, test and sample PowerShell scripts |
| [patches](../patches/) | Original source archives and adjacent compatibility diffs, PowerShell scripts, and Rust support files |
| [configuration](../configuration/) | Frozen input pins, patch hashes and the performance inventory |
| [samples](../samples/) | Sample launcher and game options |
| [docs](./) | Operating instructions, maintenance guide and historical build summaries |

### Selected upstream pull requests

Original PR and commit diffs are grouped by source in [patches](../patches/). Each `compat-*` directory beside a source archive holds its patch-specific adaptations, including PowerShell scripts and compatibility diffs. See the [patch layout and inventory](Maintenance.md#patch-archive-layout).

See the [updater](../scripts/build/Update-Larp-Custom-DLSS-RR.ps1) and [integration inventory](Maintenance.md) for the selected stack. The following tables document earlier integration selections:

| Area | PRs |
| --- | --- |
| Pipeline waits, frame submission, Streamline | [#1074](https://github.com/larpcity/larp/pull/1074), [#1419](https://github.com/larpcity/larp/pull/1419), [#1161](https://github.com/larpcity/larp/pull/1161), [#1558](https://github.com/larpcity/larp/pull/1558), [#1049](https://github.com/larpcity/larp/pull/1049) |
| Decompression and thread priority | [#666](https://github.com/larpcity/larp/pull/666), [#996](https://github.com/larpcity/larp/pull/996) |
| RAM retention and GPU residency | [#1534](https://github.com/larpcity/larp/pull/1534), [#1403](https://github.com/larpcity/larp/pull/1403), [#1450](https://github.com/larpcity/larp/pull/1450) |
| Pipeline and shader caches | [#1413](https://github.com/larpcity/larp/pull/1413), [#1313](https://github.com/larpcity/larp/pull/1313), [#1108](https://github.com/larpcity/larp/pull/1108) |
| Audio, wait telemetry and launchers | [#763](https://github.com/larpcity/larp/pull/763), [#1552](https://github.com/larpcity/larp/pull/1552), [#1308](https://github.com/larpcity/larp/pull/1308) |
| Performance overlay | [#1012](https://github.com/larpcity/larp/pull/1012), [#1013](https://github.com/larpcity/larp/pull/1013) |
| Shadow translation and replacement shaders | [#432](https://github.com/larpcity/larp/pull/432), [#521](https://github.com/larpcity/larp/pull/521) |
| Additional shader, memory and submission improvements | [#1964](https://github.com/larpcity/larp/pull/1964), [#1965](https://github.com/larpcity/larp/pull/1965), [#1966](https://github.com/larpcity/larp/pull/1966), [#1926](https://github.com/larpcity/larp/pull/1926), [#1874](https://github.com/larpcity/larp/pull/1874), [#1983](https://github.com/larpcity/larp/pull/1983), [#1959](https://github.com/larpcity/larp/pull/1959) |
| Resource refresh, native FP16 and DSP convolution | [#1025](https://github.com/larpcity/larp/pull/1025), [#759](https://github.com/larpcity/larp/pull/759), [#2264](https://github.com/larpcity/larp/pull/2264) |

The audit retains active integrations and records five historical upstream retirements (#1419, #1161, #1450, #1313, #1926) and the approved earlier omissions of #1413 and #1959. The selected performance additions are #2999 (readback/shared heap sizing), #2843 (warm pipeline startup), and #3090 (batched GPU-owned resource holds). Experimental HDR PRs #1142, #1416, #1601 and #1418 are currently disabled in the original PR list following a visual regression.

### Selected DropItLikeItsHot changes

| Source | Integrated change |
| --- | --- |
| [5e7292b](https://github.com/RicerBoy/DropItLikeItsHot/commit/5e7292bb73a159731933d811bf557787719bd534) | DLSS Ray Reconstruction port |
| [2ef9123](https://github.com/RicerBoy/DropItLikeItsHot/commit/2ef9123256876f48dc2d0bf76b8aef533f15b67f) | Cancel queued uploads for released pieces |
| [6956496](https://github.com/RicerBoy/DropItLikeItsHot/commit/69564964ecc5dc3d030cfc547d02fa0506456e5f) | Split oversized indirect dispatches into four parts |
| [451cf6b](https://github.com/RicerBoy/DropItLikeItsHot/commit/451cf6b7ef8cad7be1a026e88c8ed33b0b8ff20f) | HDR10 paper white, display detection and metadata |
| [dae497b](https://github.com/RicerBoy/DropItLikeItsHot/commit/dae497b13d5ff054c4841e0941eb4e80e16d3aec) | Filled texture levels and critical culling pipeline waits |
| [f0fcc23](https://github.com/RicerBoy/DropItLikeItsHot/commit/f0fcc23866c091b89c2273b7b5a88497009fa0bf) | Offline pipeline precompilation |
| [PR #205](https://github.com/RicerBoy/DropItLikeItsHot/pull/205) | HDR overlay encoding cache |
| [PR #197](https://github.com/RicerBoy/DropItLikeItsHot/pull/197), [PR #108](https://github.com/RicerBoy/DropItLikeItsHot/pull/108) | Selected targeted fork fixes |
| [9621280](https://github.com/RicerBoy/DropItLikeItsHot/commit/96212805248c2b83531fc4c0b1dab54c24e73082) | Selected compatibility and diagnostic fixes |
| HDR10 PQ port | Selected HDR10 color-encoding improvements |

See [Apply-SelectedForkPorts.ps1](../scripts/resolver/Apply-SelectedForkPorts.ps1) for the targeted port implementation. The additional fork XMA audio patch is excluded; the selected upstream audio PR remains in the stack.

## Requirements

- Windows x64 and PowerShell 5.1 or later.
- Git for Windows.
- Rust/Cargo with the Windows MSVC target (`x86_64-pc-windows-msvc`) and the native compiler/linker and other build dependencies required by upstream LARP.
- An existing compatible LARP installation containing `bin/larp.exe` and `bin/shader-replace`.
- Your own lawfully obtained game files and any required runtime/model DLLs. This project is an updater, not a game installer.
- Sufficient free storage and system memory for building and compiling pipelines.

## Quick start

To install the packaged launcher and compile its matching executable, follow the [Windows installation guide](Installing.md).

Clone the automation repository in PowerShell:

```powershell
git clone https://github.com/fsamareanu/CNF-Larp-Custom.git D:\work\larp-updater-source-custom
cd D:\work\larp-updater-source-custom
```

The **Build the latest source** and **Build and deploy the latest source** commands start with performance discovery in both upstream repositories. Codex records the review, presents new candidates for approval, and continues with the approved stack. Use **Check for performance improvements** for discovery and inventory maintenance alone. [Discovery workflow and inventory](Maintenance.md#performance-discovery)

After discovery and [dual-host upstream verification](Maintenance.md#larp-upstream-host-transition), start a fresh attempt and collect its mandatory integration audit:

```powershell
.\scripts\build\Rebuild.ps1 -Latest -AuditOnly
```

Review actual upstream implementation, configuration, tests and dependencies against the audit. Save the review, then assemble the same pinned attempt. [Audit review format and release checks](Maintenance.md#upstream-integration-audit)

```powershell
$review = Read-Host 'Path to the integration audit review JSON'
.\scripts\build\Rebuild.ps1 -Resume -AuditReview $review -PatchOnly
```

Fresh builds also audit the maintainability of the existing resolvers and ports. The updater runs resolver fixtures before integration. Resolver changes must reproduce a validated pinned tree and pass the workspace and supplemental regressions. [Resolver maintainability policy](AGENTS.md#upstream-resilient-integration-policy)

Build without modifying the live installation:

```powershell
.\scripts\build\Rebuild.ps1 -Resume -BuildOnly -RunTests
```

Use the [deployment and rollback commands](#deployment-and-recovery) when you're ready to install the validated build. The rebuild wrapper fast-forwards the automation repository before invoking the updater. Tracked local changes or an unexpected repository or branch can stop the update.

### Watch the live build log

In a second PowerShell window at the repository root, run:

```powershell
Get-Content .\build\logs\latest-build.log -Tail 50 -Wait
```

The updater flushes both output streams as lines arrive. The log records timestamps, stage and command boundaries, durations and exit codes. Retries append to the same live log. Each invocation also has a detailed file in `build\logs\runs\`, and each pinned attempt has an archive in `build\logs\attempts\<attempt-id>.log`. Logging starts before source checkout setup. A custom SourceRoot still uses the same live log, run details, and attempt archive. Logs stay local.

### Custom paths and options

The defaults reflect the maintainer's workstation. Override them for another installation:

```powershell
.\scripts\build\Rebuild.ps1 `
    -RepoRoot 'D:\work\larp-updater-source-custom' `
    -SourceRoot 'D:\work\larp-updater-source-custom\build' `
    -GameRoot 'D:\Games\YOURGAME\Larp'
```

Builds run workspace and supplemental D3D12/DXC regression tests in isolated caches. `-RunTests` is accepted for compatibility. For the combined rebuild and deployment entry point, use `-SkipPrecompile` to skip post-install precompile or `-PrecompileJobs 8` to control its worker count (1–64).

## Reproducing a successful build

Every validated compilation automatically publishes a pair of branches to this repository, including `-BuildOnly` and `-SkipPrecompile` runs. `-PatchOnly` and unsuccessful builds do not publish. Git for Windows must be authenticated with write access. Publication is an atomic push, before deployment; a failed push stops deployment and leaves local recovery information under `build/target/larp-snapshots/<id>/` (run the command in `publish-command.txt` to retry).

New build snapshot branches publish `build-summary.txt` alongside `build.lock.json`. A timestamped summary stays next to each local execution log, including failed runs. Read the summary for the integration decisions, configuration changes, validation results and remaining risks. [Build summary locations and historical backfill](Maintenance.md#build-summaries)

- `snapshots/source/<id>`: exact merged source commit and reachable Git history.
- `snapshots/build/<id>`: `build.lock.json` includes source, input revisions, updater and toolchain provenance, integration audit, test outcomes, warnings, durations, validation status and artifact checksums. Previously published schema-1 snapshots remain readable.

A snapshot records a successful compilation (`BUILT`), not validated gameplay. Branches should not be force-pushed or deleted. The snapshot contains no game files, saves, runtime caches or compiled executables.

### 1. Select and retrieve a snapshot

Use Developer PowerShell for Visual Studio with Git, Rust and upstream build prerequisites installed. Choose an existing ID from the list below (UTC timestamp plus source commit prefix). Use a new directory outside the rolling build workspace.

```powershell
$ErrorActionPreference = 'Stop'
$remote = 'https://github.com/fsamareanu/CNF-Larp-Custom.git'
git ls-remote --heads $remote 'refs/heads/snapshots/build/*'

$id = Read-Host 'Enter the snapshot ID (after snapshots/build/)'
$root = Join-Path 'D:\work\larp-reproduced' $id
if (Test-Path -LiteralPath $root) { throw 'Choose a new reproduction directory.' }
New-Item -ItemType Directory -Path $root -Force | Out-Null
$meta = Join-Path $root 'metadata'
$src = Join-Path $root 'source'
function Run-SnapshotGit {
    & git @args
    if ($LASTEXITCODE -ne 0) { throw "Git failed: $args" }
}
Run-SnapshotGit clone --single-branch --branch "snapshots/build/$id" $remote $meta
$lock = Get-Content -LiteralPath (Join-Path $meta 'build.lock.json') -Raw | ConvertFrom-Json
if ($lock.snapshot_id -ne $id -or $lock.status -ne 'BUILT') { throw 'Unexpected snapshot manifest.' }
Run-SnapshotGit clone --single-branch --branch "snapshots/source/$id" $remote $src
Run-SnapshotGit -C $src switch --detach $lock.source.commit
if ((Run-SnapshotGit -C $src rev-parse HEAD) -ne $lock.source.commit) { throw 'Source commit mismatch.' }
if ((Run-SnapshotGit -C $src rev-parse 'HEAD^{tree}') -ne $lock.source.tree) { throw 'Source tree mismatch.' }
if ((Get-FileHash (Join-Path $src 'Cargo.lock') -Algorithm SHA256).Hash -ne $lock.build.cargo_lock_sha256) {
    throw 'Cargo.lock hash mismatch; check checkout line-ending settings.'
}
```

### 2. Restore the compiler environment and compile

Inspect `$lock.build` and match its Rust/Cargo versions. Install the recorded Rust toolchain with `rustup toolchain install <version>` and `rustup target add x86_64-pc-windows-msvc --toolchain <version>` (replace `<version>` with the actual release reported by `rustc -Vv`). If necessary, select it with `rustup override set <version>` from the restored source directory. Match the original MSVC, Windows SDK and DXC environment as closely as possible; these native tool versions are not yet captured by the lockfile.

**Do not run `scripts/build/Rebuild.ps1` against this restored checkout.** That script fetches current upstream HEAD and reconstructs the rolling patch stack instead of reproducing the snapshot. Use the recorded Cargo arguments, replacing only the machine-specific target directory:

```powershell
Push-Location $src
try {
    rustc -Vv
    cargo -V
    $targetDir = Join-Path $src 'target'
    $cargoArgs = @($lock.build.cargo_arguments)
    $at = [Array]::IndexOf($cargoArgs, '--target-dir')
    if ($at -lt 0 -or $at + 1 -ge $cargoArgs.Count) { throw 'Missing target directory argument.' }
    $cargoArgs[$at + 1] = $targetDir
    & cargo @cargoArgs
    if ($LASTEXITCODE -ne 0) { throw 'Snapshot compilation failed.' }
} finally { Pop-Location }
```

### 3. Reproduce the executable post-processing and verify outputs

The snapshot hashes the validated deployment copy, not necessarily Cargo's raw executable. Retrieve the recorded updater revision and extract only its PE validation function through the PowerShell AST; do not execute the full updater (which would fetch new source).

```powershell
$automation = Join-Path $root 'updater'
Run-SnapshotGit clone --single-branch --branch main $remote $automation
Run-SnapshotGit -C $automation switch --detach $lock.updater.commit
$script = Join-Path $automation 'scripts\build\Update-Larp-Custom-DLSS-RR.ps1'
if (-not (Test-Path -LiteralPath $script -PathType Leaf)) {
    $script = Join-Path $automation 'migration\Update-Larp-Custom-DLSS-RR.ps1'
}
$tokens = $null; $errors = $null
$ast = [System.Management.Automation.Language.Parser]::ParseFile($script, [ref]$tokens, [ref]$errors)
if ($errors.Count) { throw 'Archived updater syntax error.' }
$fn = $ast.FindAll({ param($node)
    $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and
    $node.Name -eq 'Assert-StrippedWindowsExe'
}, $true)
if ($fn.Count -ne 1) { throw 'Expected one PE validation function.' }
. ([scriptblock]::Create($fn[0].Extent.Text))
$rawExe = Join-Path $targetDir ($lock.build.target + '\release\larp.exe')
$exe = Join-Path $root 'larp.exe'
Copy-Item -LiteralPath $rawExe -Destination $exe
Assert-StrippedWindowsExe -Path $exe -RemoveCodeView
Assert-StrippedWindowsExe -Path $exe
$actual = (Get-FileHash -LiteralPath $exe -Algorithm SHA256).Hash
Write-Host "Executable SHA256: $actual"
if ($actual -ne $lock.outputs.larp_exe_sha256) { Write-Warning 'Executable checksum differs from snapshot.' }
$shaderRoot = Join-Path $targetDir 'shader-replace'
$mismatches = @(foreach ($shader in $lock.outputs.shaders) {
    $file = Join-Path $shaderRoot $shader.path
    if (-not (Test-Path -LiteralPath $file -PathType Leaf) -or
        (Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash -ne $shader.sha256) { $shader.path }
})
$expectedPaths = @($lock.outputs.shaders | ForEach-Object { $_.path })
$unexpected = @(Get-ChildItem -LiteralPath $shaderRoot -Recurse -File | ForEach-Object {
    $relative = $_.FullName.Substring($shaderRoot.Length + 1).Replace('\', '/')
    if ($relative -notin $expectedPaths) { $relative }
})
if ($mismatches.Count -or $unexpected.Count) {
    Write-Warning 'Shader output differs from snapshot.'
    $mismatches; $unexpected
} else { Write-Host 'All replacement shader checksums match.' }
```

The executable and replacement shaders remain in the separate reproduction workspace; these steps do not install them or alter your live cache. Matching source commit/tree and Cargo.lock establishes source reproducibility. Matching all output checksums additionally establishes byte-identical outputs; differing native toolchains, build paths or compiler metadata can prevent this even with identical source. Investigate differences before treating a reproduction as binary-identical. Snapshot selection/rebuild automation is not yet implemented; the procedure above is the supported manual recovery path.

### Local publication recovery

If the GitHub push failed, find the snapshot under `build/target/larp-snapshots/<id>/`, read `build.lock.json` and execute the saved command in `publish-command.txt` after correcting authentication/network access. Both refs must publish successfully. Do not delete the local build checkout until publication has been confirmed.

## Shader and pipeline caches

The offline precompile port fills the caches from available pipeline recipes after a successful installation. The default is eight workers. Check `logs/precompile.log` for compiled, cached and failed counts. An empty or incomplete catalog may require gameplay to collect recipes first. New source revisions and shader translation settings can invalidate caches, so a first run may take longer.

## Launcher and configuration

The sample launcher and options are copied separately. Deployment preserves your installed settings.

- [launch.ps1](../samples/launch.ps1): launch-time LARP environment settings, with short descriptions of optional overrides.
- [options.ini](../samples/options.ini): title frame-rate target and stream budget.

To explicitly replace your installed launcher with the sample:

```powershell
Copy-Item -LiteralPath '.\samples\launch.ps1' `
    -Destination 'D:\Games\YOURGAME\Larp\bin\launch.ps1' -Force
```

Back up personal launcher changes first. The launcher clears inherited `LARP_*` variables, so put intended overrides inside the script after the cleanup block. The preview sample selects Streamline and leaves HDR, MFG Unlocker, and drawn-pipeline retention off by default. Ray Reconstruction is selectable in F10 or through the documented launcher override.

## Deployment and recovery

Close LARP before deploying or rolling back. Pass the installation selected for the operation using `-GameRoot`. To avoid repeating the option, put the absolute installation path on one line in `build/local-game-root.txt` in your updater checkout. This file is ignored by Git. Deploy the latest validated published build with matching local artifacts:

```powershell
$installRoot = 'D:\Games\YOURGAME\Larp'
.\scripts\deploy\Deploy-ValidatedBuild.ps1 -GameRoot $installRoot
```

To deploy a particular build, add `-SnapshotId` with its published snapshot ID. To restore the previous runtime from the latest deployment receipt, run:

```powershell
.\scripts\deploy\Deploy-ValidatedBuild.ps1 -GameRoot $installRoot -Rollback
```

The updater builds a symbol-stripped release executable, verifies the expected shader output, and checks the installed executable's SHA-256 hash. It stages deployment and saves the previous executable and shader directory under `backups/<timestamp>-<revision>/` in the installation root. A deployment failure triggers an attempted automatic rollback.

The standalone deployer uses existing artifacts and leaves offline precompile for a separate operation. It verifies the published snapshot, staged artifacts, installed files, and rollback backup.

Game saves, caches and personal launcher/settings files are separate from the executable and replacement shader deployment. The generated source checkout is disposable build workspace; do not keep uncommitted personal source changes there.

## Status and limitations

This is a rolling integration of upstream HEAD and live PR heads, not a pinned stable release. A future upstream change may introduce conflicts, compilation errors or runtime regressions. A successful patch-only run confirms source assembly, not compilation or gameplay correctness. FPS, VRAM/RAM usage, visual correctness and stability should be measured on the same route and settings before accepting a new build.

## Credits

All underlying LARP development belongs to the [larpcity/larp](https://github.com/larpcity/larp) project and its contributors. Additional fixes and ports originate from [RicerBoy/DropItLikeItsHot](https://github.com/RicerBoy/DropItLikeItsHot) and its contributors. Credit also goes to the individual PR and commit authors linked above.

CNF-Larp-Custom focuses on integration, compatibility, build automation and configuration. Upstream code and third-party components retain their respective licenses and notices. This project is unofficial and is not affiliated with the game publisher, NVIDIA or the upstream projects.

### Enhanced Ray Reconstruction

The `larp-rr` branch replaces the historical RicerBoy RR path with the reviewed Rickestrickster port. [Configuration, migration and rollback](Ray-Reconstruction.md).
