## Working branch

- Use `1.3.1-2-dev` for all development and backup commits. Verify the checkout and push destination before writing. Keep `1.3.1-1-dev` unchanged for recovery. Exclude private data, captures, and build artifacts from backups.

## Mandatory workflow optimization

- For every task, review the method for avoidable work. Reuse verified results only when their inputs and dependencies still match, batch compatible changes, and parallelize independent checks where safe. Measure the effect, preserve isolation and reproducibility, and retain every required safety, quality and acceptance check.

## Source patch review

- Keep ports minimally invasive. Reuse equivalent upstream behavior and existing extension points. Isolate new logic in focused modules with thin integration points where practical. Limit edits to shared files to what the change requires, and document why broader edits are necessary. Preserve all existing requirements, including functional parity, source formatting, attribution, replay order, safety checks and tests.

- Batch port validation by functional group. For each patch, review the source diff, formatting and conflicts, verify clean application, and retain an intermediate tree hash for bisecting. Run incremental `cargo check` per group. Immediately run targeted safety tests for high-risk changes, especially synchronization, memory ownership, unsafe code, GPU resource lifetimes and cache integrity. Investigate failures before building on the affected change.
- Defer the full regression suite until the port is assembled. Before final acceptance, require clean replay, a locked release build, the full regression suite in both submission modes, applicable D3D12/DXC checks with isolated caches, and matched gameplay and visual validation. Record results and outstanding coverage. Batching changes timing only. Preserve every existing quality gate and test.

- Always match the original source formatting in patches and adaptations, including indentation, line breaks, method chains and wrapping. Review the applied diff against the donor. Keep upstream archives byte-identical and avoid unrelated reformatting.

- For every patch on LarpHome/LarpCity v1.3.1, read the target source's AGENTS.md, PR template and asset policy first. Keep one focused change per patch. Record the motivating reproduction, goal, overlap, hot-path and unsafe costs, setting lifecycle, cache impact and actual checks. Report inherited failures separately and never weaken a guardrail to pass a test.

## Runtime configuration and rebase checks

- Whenever recorder metrics change, update both README.md and docs/Recorder.md in the same change. Document the exact user.env location, selectors, defaults, examples, units, verification steps and interpretation limits. Check the Rust report and its tests against the documented behavior.

- Prefer Rust for recorder and troubleshooting tools. Keep binaries under `bin/recorder` beside `bin/larp.exe`, recorder-owned patches under `patches/recorder`, and captures in unique private run directories. Keep recorder builds isolated from live installations.

- Follow the target release’s configuration guide. For Series X/S, put all custom `LARP_*` values, including `LARP_INPUT_SCRIPT`, in the fixture’s or installation’s `user.env` beside `options.ini`. Use one literal `NAME=value` per line and separate comment lines. Keep defaults implicit. Reserve `user.ps1` for necessary launcher logic. Preserve the shipped launcher and change live settings only with explicit approval.
- On every rebase, recheck upstream `docs/environment-variables.md` and the shipped launcher for supported names, defaults, file locations, parsing and precedence. Check samples and generated fixtures for obsolete, duplicate or shadowed overrides. Verify effective values, executable identity and cache isolation before scoring. Record discrepancies and resolve them before accepting the rebase.

## Gameplay pacing priorities

- Benchmark base frames with frame generation off. Preserve image quality and the agreed pacing profile. Exclude only the first three seconds after the first DLSS initialization and report that initial hitch separately. Keep all later transitions and reloads in the full-route score. For the fixed route report the confirmed car-to-pool cut separately from gameplay using docs/Performance.md. Prioritize sustained frame-rate losses and visible stalls.
- Prioritize eliminating gameplay frames over 100 ms, then over 66.67 ms. Improve 0.1% and 1% lows next, then reduce total excess time beyond 35 ms (aim for 15%) and counts over 50, 40 and 35 ms. Track worst frames, clusters and the worst rolling second. Compare matched runs in both orders.
- Target P99 at most 25 ms, P95 at most 20 ms and P95 absolute consecutive-frame change at most 3 ms. Retain the five-minute targets of typical 54–60 FPS, at least 90% of base intervals in band, 1% low ≥40 FPS and 0.1% low ≥30 FPS. Distinguish presentation intervals from display timing and input latency.

## Baseline promotion

- In matched reversed comparisons, allow one tie in gameplay counts above 35 ms when the other order improves, the combined reduction reaches 10%, and frames over 40 ms decrease in both orders without an increase over 50 ms. Report both orders, remaining regressions and transition-inclusive counts. Keep all correctness and stability checks.

- Promote a matched change when a performance metric improves by at least 2% and any apparent regression is inconclusive. Report the tradeoff and sample size. Preserve correctness, visual, stability and matched-run checks. Do not label a single screen a confirmed gain.
- For RecorderMain benchmarks merge configuration/recorder-main-benchmark.env into the isolated user.env once, including controls. Keep historical controls, upstream default comparisons and live profiles separate. Direct translation improved P99 from 26.45 to 25.09 ms and the 1% low from 32.12 to 33.16 FPS in one Adaptive comparison. Frames over 35 ms went from 10 to 11.


- Keep DILIH overlays in `patches/DILIH/` and its optional recorder sampler pair in `patches/DILIH/recorder/`. Preserve the recorder-first replay order.
- On acceptance move each experiment and its matching `compat-*` adaptation together into `patches/prod/<source>-<PR>/<full-commit-id>/` or `patches/prod/<full-commit-id>/` without a PR. Preserve original bytes, register hashes in `configuration/production.json`, update the replay script and guide, and verify intermediate and final source trees. See [Performance](docs/Performance.md).
- Archive superseded series under patches/legacy/<series>/ and keep historical replay separate from active patches.
