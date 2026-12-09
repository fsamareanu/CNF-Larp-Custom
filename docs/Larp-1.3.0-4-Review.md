# LARP 1.3.0-4 source review

The branch starts from upstream LARP main at [`0dee64454967c7c2bb62bd3186ffdf7b83bb3324`](https://github.com/larpcity/larp/commit/0dee64454967c7c2bb62bd3186ffdf7b83bb3324). The active patch list is [the 1.3.0-4 checkpoint](../configuration/larp-1.3.0-4-source.json). It starts from upstream for each replay. The previous integrated source and existing patch archives remain available for older builds.

| Retained functionality | Source and adaptation |
| --- | --- |
| Medium and Large F9 panels | [#1012](https://github.com/larpcity/larp/pull/1012) followed by [#1013](https://github.com/larpcity/larp/pull/1013). The Medium panel keeps the NR Picture row and the Large panel keeps the NR indicator. The two F9 fixture helpers retain their prior test-only visibility fix. |
| DLSS 5 Neural Rendering | [#3157](https://github.com/larpcity/larp/pull/3157) including its F10 controls, live status and frame-generation handoff. The warm manifest retains the upstream diagnostics exclusions and excludes only the two additional NR controls. |
| DLSS Ray Reconstruction and F10 fixes | [Rickestrickster's RR beta](https://github.com/rickestrickster/larp/commit/ed7eb434aea522679940d969a34c752badd904e8) plus the existing F10 visibility, naming and SR fallback controls. The port uses upstream's camera validation and f16 interpolation fix. The RR shader regression checks the original output independently of optimizer block placement. |

The selection excludes the previous memory, scheduling, shader-replacement, streaming and game-specific ports. In particular the #3845 cloud texture fix and the #433 present wait are absent, so prior visual and timing observations are worth retesting on this branch. Upstream's native fixes, including four-class DirectStorage priority, come from the base itself. The replacement shader directory is kept exactly as in upstream.

## Reproduce the source

Run from the CNF repository root. Git fetches only the pinned upstream commit. The script checks the SHA-256 of every compatibility patch and the Git tree after each application, then verifies an existing replay on subsequent runs.

```powershell
.\scripts\build\Replay-MinimalSource.ps1
```

The default checkout is `build/source-1.3.0-4`. To use another empty location, pass `-SourceRoot`. The replay is recorded in the consolidated build log. Use the [Windows build prerequisites](Build-and-Deployment.md#requirements) before compiling this checkout:

```powershell
Push-Location .\build\source-1.3.0-4
try {
    cargo test --locked --workspace --target x86_64-pc-windows-msvc
    if ($LASTEXITCODE -ne 0) { throw 'Workspace tests failed.' }
    cargo rustc --locked --release --no-default-features `
        --config profile.release.opt-level=3 --config profile.release.debug=0 `
        --config profile.release.debug-assertions=false --config profile.release.strip=true `
        -p larp --bin larp --target x86_64-pc-windows-msvc -- -C link-arg=/DEBUG:NONE
    if ($LASTEXITCODE -ne 0) { throw 'Release compilation failed.' }
} finally {
    Pop-Location
}
```

## Validation

The Windows x64 build and tests used source commit `33bf26f4a5900fc3ed540dbbc3c6a5d2a465eff4` and tree `c6790f0a5d2769226ddc248bfdbe0de7ff14eb72`. Attempt `20261209-161145-240` compiled in 94.226 seconds without release warnings. The workspace reported 1,281 passed, zero failed, and 55 ignored. The focused RR optimizer test, NR checks, and F10 visibility tests passed. All 14 distinct supplemental D3D12/DXC checks passed. The existing suite repeated the queue check with the historical async override disabled. This source has no separate async-submit mode.

The post-processed executable is 18,973,184 bytes and has SHA-256 `024A1EAD4929620823F1C6BBB8E999A186248E8FFEAD7B99541E1C6975026047`. All 174 compiled shader replacements and 69 sidecars were checksum-verified. In-game rendering, frame timing and memory use remain unverified.
