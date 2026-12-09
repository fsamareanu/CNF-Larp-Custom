# CNF-Larp-Custom

CNF-Larp-Custom builds a Windows NVIDIA version of [LARP](https://github.com/larpcity/larp) from source, with selected upstream fixes and integration work from [DropItLikeItsHot](https://github.com/RicerBoy/DropItLikeItsHot) and other contributors. Bring your own compatible game files.

## Get started

- [Installation](Installing.md) walks through the Windows NVIDIA preview, the automatic installer, and compiling the required executable from source.
- [Runtime configuration](Runtime-Configuration.md) explains launcher settings, defaults, and performance trade-offs.
- [DLL notices](Windows-NVIDIA-Preview-DLL-Notices.md) lists the publisher downloads, installation paths, checksums, and supplier terms for the runtime DLLs.

## Build and maintain

- [Build and deployment](Build-and-Deployment.md) covers build commands, live logging, snapshot reproduction, deployment, and rollback.
- [Maintenance guide](Maintenance.md) covers the integration stack, patch inventory, validation gates, and performance discovery.
- [1.3.0-4 source review](Larp-1.3.0-4-Review.md) lists the retained DLSS and UI changes and explains how to reproduce the source.
- [Input backups](Input-Backup.md) explains how pinned source bundles are stored, verified, and recovered.
- [Codex instructions](../AGENTS.md) define repository-wide rules. The [maintenance runbook](Maintenance-Runbook.md) records project-specific procedures. The [command cheat sheet](CheatSheet.md) lists shortcuts, and the [gameplay log guide](Gameplay-Analysis.md) explains how to investigate freezes and rendering issues.

## Graphics

- [Ray Reconstruction](Ray-Reconstruction.md) covers DLSS-RR setup and rollback. The [Neural Rendering guide](DLSS-Neural-Rendering.md) covers the optional RTX 4090 setup.

## History

- [Maintenance history](Maintenance-History.md) and [build summaries](summaries/) record earlier validation and deployment results.
- [LARP 1.3.0 review](Larp-1.3.0-Review.md) and [DropItLikeItsHot 1.2.3 review](DILIH-v1.2.3.md) document upstream parity, release fixes, and selected fork changes.
- [Frozen patch repair notes](Frozen-Patch-Repair-Notes.md) document historical replay repairs. The [environment-variable appendix](Environment-Variables.md) records an earlier pinned configuration used in source replay.
