# CNF‑Larp‑Custom – Agent Handover

## Purpose
This document provides a concise, self‑contained overview of the **CNF‑Larp‑Custom** repository and the key processes that a new OpenCode agent must understand in order to maintain the stack.  It is intended to be the first point of reference for an agent that has not seen the previous conversation history.

---

## Repository layout
```
/          – root of the repository
├─ docs/          – documentation (this handover, runbooks, summaries)
│  ├─ Agent‑Handover.md   ← this file
│  ├─ Maintenance-Runbook.md
│  ├─ Maintenance.md
│  ├─ Runtime‑Configuration.md
│  └─ Build‑and‑Deployment.md
├─ patches/        – upstream patches that have been applied
├─ scripts/        – PowerShell build / deploy scripts
│  ├─ build/
│  │  └─ Rebuild.ps1
│  └─ deploy/
│     └─ Deploy‑ValidatedBuild.ps1
├─ configuration/  – JSON configuration for OpenCode
└─ opencode.json  – OpenCode configuration file
```

## Key concepts
| Concept | Where to find it | Brief description |
|---------|------------------|-------------------|
| **Build lock** | `docs/summaries/20261207-100628-494-aa938bc3fb80/build-summary.txt` | Pin of the source revision used for the latest successful build (`c3eaa8226e420e1d9d96744babb981805b69956b`). |
| **Patch archive index** | `configuration/patch-archive-index.json` | Maps each patch archive to the SHA of the source it was applied to. |
| **Runtime configuration** | `docs/Runtime-Configuration.md` | Settings that control the behaviour of the LARP runtime. |
| **Build script** | `scripts/build/Rebuild.ps1` | Orchestrates fetching source, applying patches, compiling, testing and publishing. |
| **Deployment script** | `scripts/deploy/Deploy-ValidatedBuild.ps1` | Installs the validated build onto the target machine. |

## Maintenance workflow
The high‑level maintenance cycle is defined in **docs/Maintenance-Runbook.md** and can be summarised as:
1. **Patch selection** – choose approved upstream PRs, review the patch‑archive index and ensure no regressions.
2. **Build** – run `scripts/build/Rebuild.ps1`.  Verify that all tests pass and that the resulting artifacts match the build‑lock.
3. **Audit** – cross‑check runtime behaviour, shader hash, and integration parity.  Record any findings.
4. **Deployment** – when a new validated snapshot is produced, run `scripts/deploy/Deploy-ValidatedBuild.ps1`.
5. **Rollback** – if deployment fails, use the rollback transaction documented in the build‑and‑deployment guide.

## Authoritative files for future reference
* **AGENTS.md** – high‑level rules and conventions for the entire repository.
* **docs/Build-and-Deployment.md** – detailed command‑line usage for building and deploying.
* **docs/Maintenance.md** – integration order, patches, and history.
* **docs/Runtime-Configuration.md** – runtime settings.
* **configuration/patch-archive-index.json** – patch mapping.
* **scripts/build/Rebuild.ps1** – build entry point.
* **scripts/deploy/Deploy-ValidatedBuild.ps1** – deployment entry point.

---

## Next steps for the new agent
1. **Confirm the current branch** – ensure you are on the `local-agent` branch.
2. **Create a new commit** that adds this file (the commit message should be descriptive, e.g. `Add Agent Handover document`).
3. **Push** the commit to the remote `local-agent` branch.
4. **Do not** create a release or deploy the stack automatically.  Deployments should only occur after a formal approval or a specific request.

---

## Contact & support
* Repository maintainer: [flori](@flori)
* OpenCode team: [open@opencode.io](mailto:open@opencode.io)

---

*Version: 1.3.0‑2 – snapshot `aa938bc3fb80`*
