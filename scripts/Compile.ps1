param([string]$Source,[string]$Output,[switch]$Test,[switch]$StageShaders,[switch]$Thanontos,[switch]$NativeTranslation)
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
$Output = [IO.Path]::GetFullPath($Output, $PWD.Path)
Push-Location $Source
try {
    # Keep inherited developer inputs out of this build. Restore them even on failure.
    $saved = @{}
    $names = @('RUSTFLAGS','CARGO_ENCODED_RUSTFLAGS','CARGO_TARGET_DIR','CARGO_BUILD_TARGET','RUSTUP_TOOLCHAIN')
    $c11 = 'CFLAGS_x86_64_pc_windows_msvc'
    if (Test-Path -LiteralPath 'crates/larp-hle/src/modules/dstorage/inflate.rs') { $names += $c11 }
    $names += @(Get-ChildItem Env: | Where-Object Name -Match '^(LARP_|CARGO_PROFILE_RELEASE_|CARGO_TARGET_.*_RUSTFLAGS)' | Select-Object -ExpandProperty Name)
    foreach ($name in $names) {
        $saved[$name] = [Environment]::GetEnvironmentVariable($name)
        Remove-Item -LiteralPath "Env:$name" -ErrorAction Ignore
    }
    # libdeflate's C atomics require C11 on MSVC. Keep this target-local.
    if ($saved.ContainsKey($c11)) { [Environment]::SetEnvironmentVariable($c11, '/std:c11') }
    $env:CARGO_TARGET_DIR = Join-Path $Output 'target'
    rustc -Vv | Tee-Object "$Output/toolchain.txt"
    $features = @()
    if ($NativeTranslation) {
        if ($StageShaders -or !$Thanontos) { throw 'Native translation requires a replacement-free Thanontos package' }
        $features = @('--features','native-translation')
    }
    cargo build --release --locked -p larp --bin larp @features 2>&1 | Tee-Object "$Output/compile.log"
    if ($NativeTranslation) {
        $inventory = @(Get-Item -Path "$([WildcardPattern]::Escape($Output))/target/release/build/larp-*/out/shader-replacements.txt")
        if ($inventory.Count -ne 1 -or $inventory[0].Length -ne 0 -or (Test-Path 'target/shader-replace')) {
            throw 'Expected an empty embedded inventory and no compiled replacements'
        }
    }
    # Only stage the private tool for a source tree with the recorder applied.
    if ((Test-Path -LiteralPath 'crates/larp-recorder/Cargo.toml') -or
        (Test-Path -LiteralPath 'crates/larp-gpu/src/capture_dir.rs')) {
        & "$PSScriptRoot/Build-Recorder.ps1" -Output $Output -Test:$Test
        if ($StageShaders) {
            if ($Test) { & "$PSScriptRoot/Test-ReplacementStage.ps1" -Output $Output }
            & "$PSScriptRoot/Stage-Replacements.ps1" -Source $Source -Output $Output -Thanontos:$Thanontos
        }
        Copy-Item -LiteralPath "$Output/target/release/larp.exe" -Destination "$Output/bin/larp.exe"
    }
    if ($Test) {
        cargo test --workspace --locked --release 2>&1 | Tee-Object "$Output/tests.log"
    }
} finally {
    foreach ($entry in $saved.GetEnumerator()) {
        if ($null -eq $entry.Value) { Remove-Item -LiteralPath "Env:$($entry.Key)" -ErrorAction Ignore }
        else { [Environment]::SetEnvironmentVariable($entry.Key,$entry.Value) }
    }
    Pop-Location
}
