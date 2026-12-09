# LARP 1.3.0-4 source review

The branch starts from LARP `release/v1.3.1` at [`3c47b30bcefad3866e7e940af85f06a9c01335ea`](https://github.com/larpcity/larp/commit/3c47b30bcefad3866e7e940af85f06a9c01335ea). The [1.3.0-4 checkpoint](../configuration/larp-1.3.0-4-source.json) pins the release commit and patch order. The previous main-based checkpoint and its patch archives remain available in [commit `e52b1a0`](https://github.com/fsamareanu/CNF-Larp-Custom/commit/e52b1a0b913c3c0a0584ff4cdd545c53ac409230).

| Retained functionality | Source and adaptation |
| --- | --- |
| Medium and Large F9 panels | [#1012](https://github.com/larpcity/larp/pull/1012) followed by [#1013](https://github.com/larpcity/larp/pull/1013). The Medium panel keeps the NR Picture row and the Large panel keeps the NR indicator. The two F9 fixture helpers retain their prior test-only visibility fix. |
| DLSS 5 Neural Rendering | [#3157](https://github.com/larpcity/larp/pull/3157) including its F10 controls, live status and frame-generation handoff. The warm manifest uses the release rules plus the two NR exclusions. |
| DLSS Ray Reconstruction and F10 fixes | [Rickestrickster's RR beta](https://github.com/rickestrickster/larp/commit/ed7eb434aea522679940d969a34c752badd904e8) plus the existing F10 visibility, naming and SR fallback controls. The port uses the release's camera validation. |

The approved rollback removes [#4584](https://github.com/larpcity/larp/pull/4584) from the active replay and restores the release's shader lowering file byte for byte. The RR port omits the independent synthetic FP16 translator test that asserted the reverted behavior. The original beta diff, the #4584 archive and the previous checkpoint remain available. RR-specific tests remain in the active suite. [Previous checkpoint](https://github.com/fsamareanu/CNF-Larp-Custom/commit/9ecfb7108644e6f4c757262326148b1c161459a7)

The release's own FOV, weather, screen-effects, recommendation and frame-generation controls remain available. The settings merge retains those defaults and handlers alongside the DLSS controls and both F10 layouts. The sample explicitly disables auto-loading the MFG Unlocker until its existing opt-in is set.

The previous memory, scheduling, shader-replacement and game-specific ports remain outside the selection. The #3845 cloud texture fix and #433 present wait are absent. The release base also lacks main's DirectStorage real-time priority, failed-store drain and content-based D3D12 warm-manifest identity changes. The replacement shader directory comes unchanged from the release.

## Reproduce the source

Run from the CNF repository root. Git fetches only the pinned upstream commit. The script checks the SHA-256 of every compatibility patch and the Git tree after each application, then verifies an existing replay on subsequent runs.

```powershell
.\scripts\build\Replay-MinimalSource.ps1
```

The default checkout is `build/source-1.3.0-4-v131-no4584`. To use another empty location, pass `-SourceRoot`. The replay is recorded in the consolidated build log. Use the [Windows build prerequisites](Build-and-Deployment.md#requirements) before compiling this checkout:

```powershell
Push-Location .\build\source-1.3.0-4-v131-no4584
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

Attempt 20261209-163918-856 built source `370670d0215f20cc60eeb04fccd1489be940fff2` and tree `4fd53751dfcadfee417c22395ad51dc4fd99680b`. A fresh checkout and a repeat check reproduced the tested tree. The full Windows x64 workspace suite reported 1,311 passed, zero failed, and 54 ignored. The RR spatial bypass and both F10 layout regressions passed. All 14 distinct supplemental D3D12/DXC checks passed. The suite also repeated its queue check with the historical async override disabled.

The release compiled in 43.029 seconds with no release warnings. The post-processed executable is 19,075,584 bytes with SHA-256 `6E8F9D20490175B1C4A79F25D291509CF267FDCC2697A6457F74F5C31617D71B`. All 174 compiled shader replacements and 69 sidecars were checksum-verified. In-game rendering and performance remain unverified.
