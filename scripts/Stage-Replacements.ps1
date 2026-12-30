# Stage only the private preview's freshly compiled replacements. Cargo's
# executable goes to CARGO_TARGET_DIR, but build.rs uses the source target.
[CmdletBinding()]
param([Parameter(Mandatory)][string]$Source, [Parameter(Mandatory)][string]$Output, [switch]$Thanontos)
$ErrorActionPreference = 'Stop'
$built = Join-Path $Source 'target/shader-replace'
$dest = Join-Path $Output 'bin/shader-replace'
if (Test-Path -LiteralPath $dest) { throw "Expected a fresh output directory at $dest" }
$manifest = @(Get-Item -Path "$([WildcardPattern]::Escape($Output))/target/release/build/larp-*/out/shader-replacements.txt")
if ($manifest.Count -ne 1) { throw "Expected one replacement inventory, found $($manifest.Count)" }
$names = @(Get-Content -LiteralPath $manifest[0].FullName)
if (!$names.Count) { throw 'Empty replacement inventory' }

# Newer LarpCity inventories include sidecars. Verify those against the source
# below and leave build.rs bookkeeping out of the runtime package.
$withMetadata = !$Thanontos -and ($names -match '\.(views|interface)$').Count -gt 0
$inventory = $names
$sidecars = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
if ($withMetadata) {
    $names = @($inventory | Where-Object { $_ -cnotmatch '\.(views|interface)$' })
    foreach ($name in $inventory | Where-Object { $_ -cmatch '\.(views|interface)$' }) {
        if ([IO.Path]::GetFileName($name) -ne $name -or !$sidecars.Add($name)) {
            throw "Invalid or duplicate sidecar: $name"
        }
    }
}

# Check the embedded list and both heap layouts before exposing the binary.
$expected = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
foreach ($name in $names) {
    if ([IO.Path]::GetFileName($name) -ne $name -or $name -notlike '*.dxil' -or !$expected.Add($name)) {
        throw "Invalid or duplicate replacement name $name"
    }
}
if ($Thanontos) {
    # Use the same allowlist as build.rs. Require the exact embedded inventory.
    $keep = @(Get-Content -LiteralPath "$Source/apps/larp/retained-shaders.txt")
    if (!$keep.Count -or ($keep | Sort-Object -Unique).Count -ne $keep.Count -or
        $keep.Count -ne $names.Count) { throw 'Unexpected retained shader inventory' }
    foreach ($program in $keep) {
        if ($program -cnotmatch '^[0-9a-f]{16}\.compute$' -or "$program.dxil" -cnotin $names) {
            throw "Missing retained shader: $program"
        }
    }
}
foreach ($item in Get-ChildItem -LiteralPath "$Source/shaders/replace" -File) {
    if ($Thanontos -and $item.BaseName -cnotin $keep) { continue }
    if ($item.Extension -in '.views','.interface') {
        if ($withMetadata -and !$sidecars.Remove($item.Name)) { throw "Unlisted sidecar: $($item.Name)" }
        [void]$expected.Add($item.Name)
    } elseif ($item.Extension -eq '.hlsl') {
        $name = "$($item.BaseName).dxil"
        if (!$expected.Contains($name)) { throw "Missing from build inventory: $name" }
        if (Select-String -LiteralPath $item.FullName -Pattern '^\s*#include.*view_heap_layout\.hlsli' -Quiet) {
            [void]$expected.Add("heap-2097152/$name")
        }
    }
}
if ($sidecars.Count) { throw "Unexpected sidecars: $sidecars" }
foreach ($name in $expected) {
    $path = Join-Path $built $name
    if (![IO.File]::Exists($path) -or !(Get-Item -LiteralPath $path).Length) { throw "Missing or empty replacement: $name" }
}

# Check the entire source inventory before creating bin/shader-replace.
# A copied sidecar must match its source, not just another copy of itself.
$files = @(Get-ChildItem -LiteralPath $built -File -Recurse -Force | Where-Object {
    !$withMetadata -or $_.DirectoryName -ne (Join-Path $built '.build-state')
})
foreach ($file in $files) {
    $relative = [IO.Path]::GetRelativePath($built, $file.FullName).Replace('\','/')
    if (!$file.Length -or $file.Attributes.HasFlag([IO.FileAttributes]::ReparsePoint)) {
        throw "Invalid replacement file: $relative"
    }
    if ($file.Extension -eq '.dxil' -and $expected.Contains($file.Name) -and ($withMetadata -or !$relative.StartsWith('fast/'))) {
        # build.rs places optional variants under their vendor or counter directory.
        if ($relative -match '^(?:(?:intel|nvidia-od|rt-counts|fast)/)?(?:heap-2097152/)?[^/]+$') { continue }
    } elseif ($file.Extension -in '.views','.interface' -and $expected.Contains($relative)) {
        $original = Join-Path "$Source/shaders/replace" $relative
        if ((Get-FileHash -LiteralPath $original).Hash -ne (Get-FileHash -LiteralPath $file.FullName).Hash) {
            throw "Replacement sidecar differs from source: $relative"
        }
        continue
    }
    throw "Unexpected replacement file: $relative"
}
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