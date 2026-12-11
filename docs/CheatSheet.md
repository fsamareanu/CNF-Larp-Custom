# Codex command cheat sheet

Run Codex in the local project at **D:\work\larp-updater-source-custom**. The authoritative operating instructions are [AGENTS.md](https://github.com/fsamareanu/CNF-Larp-Custom/blob/main/AGENTS.md).

## 1. Official project commands

Enter these prompts in Codex:

| Command | Action |
| --- | --- |
| **Check for performance improvements** | Research both repositories, rank candidates and update the persistent performance inventory. No build or deployment. |
| **Build the latest source** | Discover performance improvements, fetch latest HEAD and PRs, audit upstreamed functionality, resolve conflicts, compile, test and publish snapshots. No deployment. |
| **Build and deploy the latest source** | Complete the validated build workflow and safely install the resulting build. |
| **Deploy the latest validated build** | Install previously validated artifacts without refreshing upstream or recompiling. |
| **Analyze the latest gameplay log** | Automatically read the default local play.log, diagnose issues, research both GitHub repositories, recommend verified solutions and save a local report. No runtime changes. |
| **Rollback the latest deployment** | Verify the backup and restore the previous installation. |

Performance discovery covers [larpcity/larp](https://github.com/larpcity/larp) and [RicerBoy/DropItLikeItsHot](https://github.com/RicerBoy/DropItLikeItsHot), including unmerged PRs, commits, feature branches, benchmarks and dependencies. New, previously unapproved integrations require explicit user approval.

## 2. Additional useful prompts

These are natural-language requests, not formally registered maintenance commands.

| Prompt | Purpose |
| --- | --- |
| Check which of our PRs are already upstream. | Audit redundant integrations and identify candidates for retirement. |
| Resume the current pinned build and resolve all remaining errors. | Continue troubleshooting without changing upstream revisions. |
| Compare the last two validated builds. | Identify source, integration, compilation and regression-test differences. |
| Review the current patch resolvers and make them more generic. | Improve resilience to unrelated upstream source changes. |
| Validate project instructions. | Check AGENTS.md completeness, contradictions and instruction-loading limits. |
| Check the latest build logs for errors and warnings. | Inspect centralized logging and investigate outstanding problems. |
| Commit and push all validated project changes. | Publish verified changes to GitHub. |
| Pull the latest custom repository and reload AGENTS.md. | Synchronize instructions before starting a new task. |

The gameplay command reads `logs/play.log` under the configured installation by default (including `play.log.err` if present). Reports are saved under `build\logs\gameplay-analysis\`. See the [analysis procedure](https://github.com/fsamareanu/CNF-Larp-Custom/blob/main/docs/Gameplay-Analysis.md).

## 3. Performance-specific research prompts

| Prompt | Focus |
| --- | --- |
| Check for FPS improvements | Average FPS and GPU throughput |
| Check for frame-time improvements | Stuttering and 1% lows |
| Check for RAM and VRAM optimizations | Memory retention and commit pressure |
| Check for pipeline compilation improvements | PSO stalls and cache efficiency |
| Check for RTX 4090 optimizations | NVIDIA Ada-specific improvements |
| Check for Intel hybrid CPU optimizations | P-core/E-core scheduling |
| Check for DirectStorage improvements | Asset streaming and decompression |
| Check for graphical artifact fixes | Shadows, textures and flickering |
| Check for DLSS RR and Streamline improvements | Upscaling and frame generation |
| Check for audio performance improvements | Audio stuttering and CPU overhead |

## 4. Manual PowerShell commands

Run from the custom repository:

~~~powershell
cd D:\work\larp-updater-source-custom
~~~

| Action | Command |
| --- | --- |
| Fetch and audit fresh inputs | `.\scripts\build\Rebuild.ps1 -Latest -AuditOnly` |
| Submit completed integration review | `.\scripts\build\Rebuild.ps1 -Resume -AuditReview <review.json> -PatchOnly` |
| Replay reviewed patch stack | `.\scripts\build\Rebuild.ps1 -Resume -PatchOnly` |
| Compile and test pinned build | `.\scripts\build\Rebuild.ps1 -Resume -BuildOnly -RunTests` |
| Log completed performance discovery | `.\scripts\build\Rebuild.ps1 -PerformanceDiscoveryOnly` |
| Deploy validated build | `.\scripts\deploy\Deploy-ValidatedBuild.ps1` |
| Rollback | `.\scripts\deploy\Deploy-ValidatedBuild.ps1 -Rollback` |
| Synchronize custom repository | git pull --ff-only origin main |

For a fresh attempt, the audit requires a completed source review before patch application. Replace the review.json placeholder with the actual reviewed JSON path. Let Codex handle the audit and review rather than manually running each stage.

The PerformanceDiscoveryOnly switch records an existing discovery review; it does not independently perform the agent's GitHub research.

## 5. Monitor live execution

~~~powershell
gc D:\work\larp-updater-source-custom\build\logs\latest-build.log -Tail 50 -Wait
~~~

Press Ctrl+C to stop monitoring without interrupting the build.

Read `build-summary.txt` beside the manifest in the validated snapshot folder. Failed execution summaries stay beside their timestamped run logs. Use the runtime configuration audit to review default behavior and optional sample switches before changing any installed setting. [Build summaries](https://github.com/fsamareanu/CNF-Larp-Custom/blob/main/docs/Maintenance.md#build-summaries) · [Runtime configuration audit](https://github.com/fsamareanu/CNF-Larp-Custom/blob/main/docs/Runtime-Configuration.md)

## 6. Important project files

| File | Purpose |
| --- | --- |
| [AGENTS.md](https://github.com/fsamareanu/CNF-Larp-Custom/blob/main/AGENTS.md) | Permanent Codex instructions |
| [Gameplay-Analysis.md](https://github.com/fsamareanu/CNF-Larp-Custom/blob/main/docs/Gameplay-Analysis.md) | Mandatory local gameplay diagnosis and GitHub research workflow |
| [performance-candidates.json](https://github.com/fsamareanu/CNF-Larp-Custom/blob/main/configuration/performance-candidates.json) | Performance candidate inventory |
| [Maintenance guide](https://github.com/fsamareanu/CNF-Larp-Custom/blob/main/docs/Maintenance.md) | Integration inventory and validation |
| [launch.ps1](https://github.com/fsamareanu/CNF-Larp-Custom/blob/main/samples/launch.ps1) | Approved sample launcher configuration |
| [options.ini](https://github.com/fsamareanu/CNF-Larp-Custom/blob/main/samples/options.ini) | Approved sample game options |
| [IntegrationAudit.ps1](https://github.com/fsamareanu/CNF-Larp-Custom/blob/main/scripts/resolver/IntegrationAudit.ps1) | Upstream integration audit |
| [Deploy-ValidatedBuild.ps1](https://github.com/fsamareanu/CNF-Larp-Custom/blob/main/scripts/deploy/Deploy-ValidatedBuild.ps1) | Verified deployment and rollback |

## 7. Everyday workflow

1. **Check for performance improvements.**
2. Review and explicitly approve interesting candidates.
3. **Build and deploy the latest source.**
4. Play the game.
5. **Analyze the latest gameplay log.**
6. Keep the build if satisfactory; investigate or use **Rollback the latest deployment** if regressions occur.

The three most commonly used prompts are:

- Check for performance improvements.
- Build and deploy the latest source.
- Analyze the latest gameplay log.

Build-only requests never deploy automatically. Deployment and rollback preserve launch.ps1, options.ini, saves, game data and runtime caches. A successful build and regression suite do not establish gameplay performance improvements.

Keep this cheat sheet synchronized with AGENTS.md whenever the supported commands change.
