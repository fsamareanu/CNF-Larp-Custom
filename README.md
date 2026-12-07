# CNF-Larp-Custom

A curated, source-built LARP distribution based on the latest fetched `main` (HEAD) of [larpcity/larp](https://github.com/larpcity/larp), with selected upstream pull requests and cherry-picked fixes from [RicerBoy/DropItLikeItsHot](https://github.com/RicerBoy/DropItLikeItsHot).

This is an independent integration project, not a separate emulator written from scratch, an official LARP release, or a wholesale copy of the DropItLikeItsHot fork. The repository holds the migration/build automation, reviewed patches, targeted source ports and sample configuration used to reconstruct a custom LARP build from upstream source.

## Goals

- Follow upstream LARP development while retaining a curated set of improvements.
- Improve native FPS, frame pacing, shader compilation and CPU/GPU utilization.
- Reduce avoidable memory retention, texture-streaming defects and compilation stutter.
- Preserve DLSS, Streamline frame generation, Ray Reconstruction and HDR functionality.
- Make the custom build repeatable for a given set of upstream revisions, with explicit conflict handling and rollback of failed deployments.

Performance improvements are candidates, not guaranteed gains. The sample configuration is oriented toward a Windows NVIDIA RTX 4090 system; other hardware may require different settings.

## How the source stack is assembled

Each rebuild fetches the current upstream main and selected PR heads. The generated source checkout is separate from this repository and is reconstructed rather than maintained as a permanent divergent source branch.

1. Check out the latest fetched `larpcity/larp` main commit.
2. Merge the original selected upstream PRs.
3. Apply the archived DLSS Ray Reconstruction port.
4. Cherry-pick or adapt the selected DropItLikeItsHot commits and PR changes.
5. Merge the additional upstream performance PRs.
6. Build the Windows x64 release executable and replacement shaders, unless patch-only mode was requested.

Known merge conflicts are resolved by reviewed handlers. Unexpected conflicts stop the process before build or deployment instead of silently dropping patches. Some fork changes are deliberately ported rather than merged wholesale, so that unrelated fork history and incompatible implementations are not imported.

### Selected upstream pull requests

The authoritative list is in [Update-Larp-Custom-DLSS-RR.ps1](migration/Update-Larp-Custom-DLSS-RR.ps1). The current configured selection includes:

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

PRs already integrated into upstream main do not need to be independently reapplied. Experimental HDR PRs #1142, #1416, #1601 and #1418 are currently disabled in the original PR list following a visual regression.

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

See [Apply-SelectedForkPorts.ps1](migration/Apply-SelectedForkPorts.ps1) for the targeted port implementation. The additional fork XMA audio patch is excluded; the selected upstream audio PR remains in the stack.

## Requirements

- Windows x64 and PowerShell 5.1 or later.
- Git for Windows.
- Rust/Cargo with the Windows MSVC target (`x86_64-pc-windows-msvc`) and the native compiler/linker and other build dependencies required by upstream LARP.
- An existing compatible LARP installation containing `bin/larp.exe` and `bin/shader-replace`.
- Your own lawfully obtained game files and any required runtime/model DLLs. This project is an updater, not a game installer.
- Sufficient free storage and system memory for building and compiling pipelines.

## Quick start

Clone the automation repository in PowerShell:

```powershell
git clone https://github.com/fsamareanu/CNF-Larp-Custom.git D:\work\larp-updater-source-custom
cd D:\work\larp-updater-source-custom
```

Validate and assemble the complete patch stack without compiling or installing:

```powershell
.\migration\Rebuild.ps1 -PatchOnly
```

Build without modifying the live installation:

```powershell
.\migration\Rebuild.ps1 -BuildOnly
```

Build and deploy the custom release:

```powershell
.\migration\Rebuild.ps1
```

Close LARP before deployment. The wrapper fast-forwards the automation repository before invoking the updater. Tracked local changes or an unexpected repository/branch can stop the update.

### Custom paths and options

The defaults reflect the maintainer's workstation. Override them for another installation:

```powershell
.\migration\Rebuild.ps1 `
    -RepoRoot 'D:\work\larp-updater-source-custom' `
    -SourceRoot 'D:\work\larp-updater-source-custom\build' `
    -GameRoot 'D:\Games\Grand Theft Auto VI\CNF-Larp'
```

Run upstream workspace tests before the release build with `-RunTests`. Use `-SkipPrecompile` to skip the post-install offline shader/pipeline precompile, or `-PrecompileJobs 8` to control its worker count (1–64).

## Shader and pipeline caches

The offline precompile port fills the caches from available pipeline recipes after a successful installation. The default is eight workers. Check `logs/precompile.log` for compiled, cached and failed counts. An empty or incomplete catalog may require gameplay to collect recipes first. New source revisions and shader translation settings can invalidate caches, so a first run may take longer.

## Launcher and configuration

Sample files live in [migration/samples](migration/samples). They are not automatically deployed over your personal configuration.

- [launch.ps1](migration/samples/launch.ps1): launch-time LARP environment settings, with short descriptions of optional overrides.
- [options.ini](migration/samples/options.ini): title frame-rate target and stream budget.

To explicitly replace your installed launcher with the sample:

```powershell
Copy-Item -LiteralPath '.\migration\samples\launch.ps1' `
    -Destination 'D:\Games\Grand Theft Auto VI\CNF-Larp\bin\launch.ps1' -Force
```

Back up personal launcher changes first. The launcher clears inherited `LARP_*` variables, so put intended overrides inside the script after the cleanup block. The sample uses Streamline, HDR, MFG and selected performance overrides; it is a tuning starting point rather than a universally optimal configuration. Ray Reconstruction is selectable in F10 or through the documented launcher override.

## Deployment and recovery

The updater builds a symbol-stripped release executable, verifies the expected shader output, and checks the installed executable's SHA-256 hash. It stages deployment and saves the previous executable and shader directory under `backups/<timestamp>-<revision>/` in the installation root. A deployment failure triggers an attempted automatic rollback.

Game saves, caches and personal launcher/settings files are separate from the executable and replacement shader deployment. The generated source checkout is disposable build workspace; do not keep uncommitted personal source changes there.

## Status and limitations

This is a rolling integration of upstream HEAD and live PR heads, not a pinned stable release. A future upstream change may introduce conflicts, compilation errors or runtime regressions. A successful patch-only run confirms source assembly, not compilation or gameplay correctness. FPS, VRAM/RAM usage, visual correctness and stability should be measured on the same route and settings before accepting a new build.

## Credits

All underlying LARP development belongs to the [larpcity/larp](https://github.com/larpcity/larp) project and its contributors. Additional fixes and ports originate from [RicerBoy/DropItLikeItsHot](https://github.com/RicerBoy/DropItLikeItsHot) and its contributors. Credit also goes to the individual PR and commit authors linked above.

CNF-Larp-Custom focuses on integration, compatibility, build automation and configuration. Upstream code and third-party components retain their respective licenses and notices. This project is unofficial and is not affiliated with Rockstar Games, NVIDIA or the upstream projects.
