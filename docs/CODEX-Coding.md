# Coding and porting for CNF-Larp-Custom

Use this guide together with the repository and upstream instructions. Check the working tree and identify the destination head before changing code.

## Research before proposing a solution

- Read the source PR, patch or commit and the associated discussions before proposing any solution. Check conversation comments, submitted reviews, inline review threads, referenced issues, linked PRs and follow-up commits. For a standalone patch, find the source discussion or record where you looked and what was unavailable.
- Search for the latest source revision, successor PRs and merged equivalents every time you write or port a change. Confirm the behavior in the latest source before reusing an archive or compatibility patch. Record the exact revision you actually use so the resulting tree can be reproduced.
- Match GitHub and `git.larpcity.xyz` records by title, revision and source diff. Apply guidance to the current head and the integrated tree. Recheck whether a requested change already landed or whether a later revision invalidated an earlier approval.
- Identify the reproduction, profiled hotspot or broken invariant. Compare the current code, its callers and sibling paths. Look for upstream overlap before adding a new path or helper. Link the exact source and the review comments that informed the proposal.

## Keep functional changes small and replayable

- Prefer the existing implementation and shared helpers. Use `larp_core::switch::on` for boolean environment switches, preserve defaults, and state what evidence would justify promoting or removing a new opt-in.
- Keep upstream patch bytes intact. Place a narrowly scoped adaptation beside its source in a matching `compat-*` directory. Each code and compatibility change gets a focused commit with the pin, reason, dependencies and source links. Record the actual replay order and verify the final Git tree.
- Call out lock order, resource lifetime, fence ownership, memory accounting and release paths when they change. Charge budget before unlocked allocation, release it on failure, and include outstanding work in the bound. Gate workarounds to affected hardware and preserve fallback paths.
- Preserve cache identity across adapter, driver and PIX mode. Record shader and pipeline cache impact. Register new shader translator sources where upstream expects them and name shaders whose generated code changes.

## Verify the normal entry point

- Test the behavior through the affected entry point. Use typed assertions, deterministic synchronization for concurrency tests, isolation for process-global state, and coverage for failure, retry and fallback. When a feature gate changes a code path, check both the normal and relevant feature-enabled builds.
- Compare base and head on the same hardware, driver, settings, route and cache state. Alternate runs when practical. Report typical performance, p95/p99, memory and the subsystem cost that the change targets. Keep shader and renderer validation separate by backend or wave size where relevant, and report unavailable hardware or tools explicitly.
- Review the exact resulting diff for accidental scope changes and formatting churn. Keep private logs and assets out of Git. Document release and regression results with enough detail to reproduce them.
- Monitor `play.log` during every automated gameplay run and review the saved log. Fix misleading warnings at their source or move expected conditions to the appropriate log level. Preserve actionable warnings, error details, and the raw local log. Report unresolved diagnostics before marking validation complete.
- Prefer built-in `LARP_INPUT_SCRIPT` over external key injection. Keep the harness focused, document assumptions and non-obvious code, and use the existing input, launch and timing paths.
- Capture a game-window screenshot every 30 seconds during automated gameplay. Review the sequence for obvious corruption and ask the user to review ambiguous frames. Keep these files in `build/screenshots/<unique-run-id>` outside the cleanup scope.

## Propose instruction improvements

When the work reveals a reusable practice, propose the wording and where it belongs. Use `AGENTS.md` for a short rule that must always be loaded, or this guide for coding and porting details. Apply instruction updates only after the user approves them manually.
