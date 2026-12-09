# LARP 1.3.0-4 source review

The branch starts from LARP `release/v1.3.1` at [`3c47b30bcefad3866e7e940af85f06a9c01335ea`](https://github.com/larpcity/larp/commit/3c47b30bcefad3866e7e940af85f06a9c01335ea). The [1.3.0-4 checkpoint](../configuration/larp-1.3.0-4-source.json) pins the release commit and patch order. The previous main-based checkpoint and its patch archives remain available in [commit `e52b1a0`](https://github.com/fsamareanu/CNF-Larp-Custom/commit/e52b1a0b913c3c0a0584ff4cdd545c53ac409230).

| Retained functionality | Source and adaptation |
| --- | --- |
| Medium and Large F9 panels | [#1012](https://github.com/larpcity/larp/pull/1012) followed by [#1013](https://github.com/larpcity/larp/pull/1013). The Medium panel keeps the NR Picture row and the Large panel keeps the NR indicator. The two F9 fixture helpers retain their prior test-only visibility fix. |
| DLSS 5 Neural Rendering | [#3157](https://github.com/larpcity/larp/pull/3157) including its F10 controls, live status and frame-generation handoff. The warm manifest uses the release rules plus the two NR exclusions. |
| DLSS Ray Reconstruction and F10 fixes | [Rickestrickster's RR beta](https://github.com/rickestrickster/larp/commit/ed7eb434aea522679940d969a34c752badd904e8) plus the existing F10 visibility, naming and SR fallback controls. The port uses the release's camera validation and carries the [upstream f16 interpolation fix](https://github.com/larpcity/larp/commit/255bede955fbe5dd31a25559dd8930ee70b7ccdc) as an RR prerequisite. |

The release's own FOV, weather, screen-effects, recommendation and frame-generation controls remain available. The settings merge retains those defaults and handlers alongside the DLSS controls and both F10 layouts. The sample explicitly disables auto-loading the MFG Unlocker until its existing opt-in is set.

The previous memory, scheduling, shader-replacement and game-specific ports remain outside the selection. The #3845 cloud texture fix and #433 present wait are absent. The release base also lacks main's DirectStorage real-time priority, failed-store drain and content-based D3D12 warm-manifest identity changes. The replacement shader directory comes unchanged from the release.

## Reproduce the source

Run from the CNF repository root. Git fetches only the pinned upstream commit. The script checks the SHA-256 of every compatibility patch and the Git tree after each application, then verifies an existing replay on subsequent runs.

```powershell
.\scripts\build\Replay-MinimalSource.ps1
```

The default checkout is `build/source-1.3.0-4-v131`. To use another empty location, pass `-SourceRoot`. The replay is recorded in the consolidated build log. Use the [Windows build prerequisites](Build-and-Deployment.md#requirements) before compiling this checkout:

```powershell
Push-Location .\build\source-1.3.0-4-v131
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

The first compile exposed the release recommendation panel's call to the old settings label API. The compatibility port now gives it the current F10 visibility context. The successful retry `20261209-163134-387` used source commit `e42eb7c6578afdc44b4f720fdc18f1cc8eb6b0e3` and tree `4b3977f52eaca7772b8833b2425c3bc1bdf577e5`.

The Windows x64 release compiled in 99.062 seconds with no release warnings. The workspace reported 1,314 passed, zero failed, and 54 ignored. The focused RR and f16 interpolation tests and the F10 visibility regression passed. All 14 distinct supplemental D3D12/DXC checks passed. The existing suite repeated its queue check with the historical async override disabled. This source has one submission mode.

The post-processed executable is 19,085,824 bytes with SHA-256 `CC21CE94FC13DFC7D52049DBF2D4C1C986005367A3C1AFA26ADE772BE2AF2B3C`. All 174 compiled shader replacements and 69 sidecars were checksum-verified. Gameplay, visual quality, and performance remain unverified.
