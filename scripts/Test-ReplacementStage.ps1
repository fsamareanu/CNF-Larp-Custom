# Exercise staging without Cargo, DXC, or any shader or game data.
[CmdletBinding()]
param([Parameter(Mandatory)][string]$Output)
$ErrorActionPreference = 'Stop'
$root = Join-Path $Output "staging-test-$([guid]::NewGuid().ToString('N'))"
$src = Join-Path $root 'source'
$built = Join-Path $src 'target/shader-replace'
$inventory = Join-Path $root 'target/release/build/larp-test/out/shader-replacements.txt'
$name = '0123456789abcdef.compute'
function Put-FixtureFile([string]$Path, [string]$Text) {
    [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($Path))
    [IO.File]::WriteAllText($Path, $Text)
}
function Assert-StageFailure([string]$Expected) {
    try { & "$PSScriptRoot/Stage-Replacements.ps1" -Source $src -Output $root }
    catch {
        if (!$_.Exception.Message.Contains($Expected)) { throw }
        return
    }
    throw "Expected failure containing $Expected"
}

Put-FixtureFile "$src/shaders/replace/$name.hlsl" '#include "view_heap_layout.hlsli"'
Put-FixtureFile $inventory "$name.dxil"
Assert-StageFailure "Missing or empty replacement: $name.dxil"
Put-FixtureFile "$built/$name.dxil" 'base'
Assert-StageFailure "Missing or empty replacement: heap-2097152/$name.dxil"
Put-FixtureFile "$built/heap-2097152/$name.dxil" 'large'
Put-FixtureFile "$built/intel/$name.dxil" 'vendor'
Put-FixtureFile "$src/shaders/replace/$name.views" 'view'
Assert-StageFailure "Missing or empty replacement: $name.views"
Put-FixtureFile "$built/$name.views" 'outdated'
Assert-StageFailure "Replacement sidecar differs from source: $name.views"
Put-FixtureFile "$built/$name.views" 'view'
Put-FixtureFile "$built/rt-counts/heap-2097152/$name.dxil" ''
Assert-StageFailure "Invalid replacement file: rt-counts/heap-2097152/$name.dxil"
Put-FixtureFile "$built/rt-counts/heap-2097152/$name.dxil" 'diagnostic'
& "$PSScriptRoot/Stage-Replacements.ps1" -Source $src -Output $root
if ([IO.File]::ReadAllText("$root/bin/shader-replace/intel/$name.dxil") -ne 'vendor') {
    throw 'Missing vendor variant'
}
Assert-StageFailure 'Expected a fresh output directory'

# Check each unexpected file in an independent fixture.
foreach ($extra in 'ffffffffffffffff.compute.dxil','private.log',"unknown/$name.dxil") {
    $root = Join-Path $Output "reject-$([guid]::NewGuid().ToString('N'))"
    Put-FixtureFile "$root/target/release/build/larp-test/out/shader-replacements.txt" "$name.dxil"
    $src = Join-Path $root 'source'
    Put-FixtureFile "$src/shaders/replace/$name.hlsl" 'source'
    Put-FixtureFile "$src/target/shader-replace/$name.dxil" 'base'
    Put-FixtureFile "$src/target/shader-replace/$extra" 'unexpected'
    Assert-StageFailure "Unexpected replacement file: $extra"
    if (Test-Path -LiteralPath "$root/bin/shader-replace") { throw 'Unexpected files reached the package' }
}

# The translator package must match the embedded inventory exactly. A source
# outside the selected set must never enter the staged directory.
$root = Join-Path $Output "retained-$([guid]::NewGuid().ToString('N'))"
$src = Join-Path $root 'source'
$built = Join-Path $src 'target/shader-replace'
$inventory = "$root/target/release/build/larp-test/out/shader-replacements.txt"
$other = 'fedcba9876543210.compute'
Put-FixtureFile "$src/apps/larp/retained-shaders.txt" $name
Put-FixtureFile "$src/shaders/replace/$name.hlsl" '#include "view_heap_layout.hlsli"'
Put-FixtureFile "$src/shaders/replace/$name.interface" 'layout'
Put-FixtureFile "$src/shaders/replace/$other.hlsl" 'other'
Put-FixtureFile "$built/$name.dxil" 'base'
Put-FixtureFile "$built/$name.interface" 'layout'
Put-FixtureFile "$built/heap-2097152/$name.dxil" 'large'
foreach ($bad in @("$name.dxil`n$other.dxil","$other.dxil")) {
    Put-FixtureFile $inventory $bad
    try { & "$PSScriptRoot/Stage-Replacements.ps1" -Source $src -Output $root -Thanontos }
    catch {
        if ($_.Exception.Message -notmatch '^(Unexpected retained shader inventory|Missing retained shader:)') { throw }
        continue
    }
    throw 'Unexpected embedded inventory accepted'
}
Put-FixtureFile $inventory "$name.dxil"
& "$PSScriptRoot/Stage-Replacements.ps1" -Source $src -Output $root -Thanontos
if (@(Get-ChildItem "$root/bin/shader-replace" -File -Recurse).Count -ne 3) {
    throw 'Unexpected retained file count'
}


# RecorderMain embeds sidecars and also produces fast variants and private build state.
$root = Join-Path $Output "metadata-$([guid]::NewGuid().ToString('N'))"
$src = Join-Path $root 'source'
$built = Join-Path $src 'target/shader-replace'
$inventory = Join-Path $root 'target/release/build/larp-test/out/shader-replacements.txt'
Put-FixtureFile "$src/shaders/replace/$name.hlsl" 'source'
Put-FixtureFile "$built/$name.dxil" 'base'
Put-FixtureFile "$built/fast/$name.dxil" 'variant'
Put-FixtureFile "$built/.build-state/compile.lock" ''
foreach ($ext in 'views','interface') {
    Put-FixtureFile "$src/shaders/replace/$name.$ext" $ext
    Put-FixtureFile "$built/$name.$ext" $ext
}
$entries = @("$name.dxil","$name.views","$name.interface")
Put-FixtureFile $inventory (($entries + "$name.views") -join [char]10)
Assert-StageFailure 'Invalid or duplicate sidecar'
Put-FixtureFile $inventory ($entries[0..1] -join [char]10)
Assert-StageFailure 'Unlisted sidecar'
Put-FixtureFile $inventory ($entries -join [char]10)
& "$PSScriptRoot/Stage-Replacements.ps1" -Source $src -Output $root
if (!(Test-Path "$root/bin/shader-replace/fast/$name.dxil") -or (Test-Path "$root/bin/shader-replace/.build-state")) {
    throw 'Incorrect RecorderMain variant or build state'
}
