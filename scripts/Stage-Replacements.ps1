# Stage only the private preview's freshly compiled replacements. Cargo's
# executable goes to CARGO_TARGET_DIR, but build.rs uses the source target.
[CmdletBinding()]
param([Parameter(Mandatory)][string]$Source, [Parameter(Mandatory)][string]$Output)
$ErrorActionPreference = 'Stop'
$built = Join-Path $Source 'target/shader-replace'
$dest = Join-Path $Output 'bin/shader-replace'
if (Test-Path -LiteralPath $dest) { throw "Expected a fresh output directory at $dest" }
$manifest = @(Get-Item -Path "$([WildcardPattern]::Escape($Output))/target/release/build/larp-*/out/shader-replacements.txt")
if ($manifest.Count -ne 1) { throw "Expected one replacement inventory, found $($manifest.Count)" }
$names = @(Get-Content -LiteralPath $manifest[0].FullName)
if (!$names.Count) { throw 'Empty replacement inventory' }

# Check the embedded list and both heap layouts before exposing the binary.
$expected = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
foreach ($name in $names) {
    if ([IO.Path]::GetFileName($name) -ne $name -or $name -notlike '*.dxil' -or !$expected.Add($name)) {
        throw "Invalid or duplicate replacement name $name"
    }
}
foreach ($item in Get-ChildItem -LiteralPath "$Source/shaders/replace" -File) {
    if ($item.Extension -in '.views','.interface') {
        [void]$expected.Add($item.Name)
    } elseif ($item.Extension -eq '.hlsl') {
        $name = "$($item.BaseName).dxil"
        if (!$expected.Contains($name)) { throw "Missing from build inventory: $name" }
        if (Select-String -LiteralPath $item.FullName -Pattern '^\s*#include.*view_heap_layout\.hlsli' -Quiet) {
            [void]$expected.Add("heap-2097152/$name")
        }
    }
}
foreach ($name in $expected) {
    $path = Join-Path $built $name
    if (![IO.File]::Exists($path) -or !(Get-Item -LiteralPath $path).Length) { throw "Missing or empty replacement: $name" }
}

# Include the compiler's vendor-specific and diagnostic variants as well.
$files = Get-ChildItem -LiteralPath $built -File -Recurse
foreach ($file in $files) {
    $relative = [IO.Path]::GetRelativePath($built, $file.FullName)
    $target = Join-Path $dest $relative
    [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($target))
    [IO.File]::Copy($file.FullName, $target)
    if ((Get-FileHash -LiteralPath $file.FullName).Hash -ne (Get-FileHash -LiteralPath $target).Hash) {
        throw "Replacement checksum mismatch: $relative"
    }
}
Write-Host "Verified $($files.Count) replacement files including $($names.Count) base shaders."