param([string]$Source,[string]$Output,[switch]$Test)
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
$Output = [IO.Path]::GetFullPath($Output, $PWD.Path)
Push-Location $Source
try {
    # Keep inherited developer inputs out of this build. Restore them even on failure.
    $saved = @{}
    $names = @('RUSTFLAGS','CARGO_ENCODED_RUSTFLAGS','CARGO_TARGET_DIR','CARGO_BUILD_TARGET','RUSTUP_TOOLCHAIN')
    $names += @(Get-ChildItem Env: | Where-Object Name -Match '^(LARP_|CARGO_PROFILE_RELEASE_|CARGO_TARGET_.*_RUSTFLAGS)' | Select-Object -ExpandProperty Name)
    foreach ($name in $names) {
        $saved[$name] = [Environment]::GetEnvironmentVariable($name)
        Remove-Item -LiteralPath "Env:$name" -ErrorAction Ignore
    }
    $env:CARGO_TARGET_DIR = Join-Path $Output 'target'
    rustc -Vv | Tee-Object "$Output/toolchain.txt"
    cargo build --release --locked -p larp --bin larp 2>&1 | Tee-Object "$Output/compile.log"
    # Only stage the private tool for a source tree with the recorder applied.
    if ((Test-Path -LiteralPath 'crates/larp-recorder/Cargo.toml') -or
        (Test-Path -LiteralPath 'crates/larp-gpu/src/capture_dir.rs')) {
        $tools = Join-Path $Output 'bin/recorder'
        [IO.Directory]::CreateDirectory($tools) | Out-Null
        rustc --edition 2024 -O "$PSScriptRoot/recorder_inspect.rs" -o "$tools/recorder-inspect.exe"
        Copy-Item -LiteralPath "$Output/target/release/larp.exe" -Destination "$Output/bin/larp.exe"
        if ($Test) {
            rustc --edition 2024 --test "$PSScriptRoot/recorder_inspect.rs" -o "$tools/recorder-tests.exe"
            & "$tools/recorder-tests.exe"
        }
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
