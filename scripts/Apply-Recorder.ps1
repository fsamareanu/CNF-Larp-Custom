#Requires -Version 7.4
# Apply only to a fresh, isolated SourceOnly build. Never alter an installed copy.
[CmdletBinding()]
param([Parameter(Mandatory)][string]$Source, [switch]$FreshObjectUploads, [switch]$FirstSweepUploads, [switch]$RayTracingTables, [switch]$MipLock, [switch]$MipReserve, [switch]$RampSnapshot, [switch]$ComputePriming, [switch]$Baseline, [switch]$LegacyRecorder)
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
$base = '17ed4c1d53f6e6154d10b5fa9620f57eafe24336'
$expected = 'f8361a1e7cbe3b96eefe4832936f0a24a248fc5b'
$order = Get-Content "$PSScriptRoot/../configuration/recorder.json" -Raw | ConvertFrom-Json
$inputTree = git -C $Source write-tree
$first = $inputTree -ceq $order.stages.'08-exact'
if (!$first -and $inputTree -cne $base) { throw 'Unexpected source index' }
if ($first -and $LegacyRecorder) { throw 'Legacy replay requires the original donor tree' }
git -C $Source diff --quiet
# Each stage has a legacy and modular tree. Verify both paths at the same boundaries.
$targets = @{}
if ($LegacyRecorder) {
    $files = @(Get-ChildItem "$PSScriptRoot/../patches/legacy/recorder" -File -Filter '*.patch' | Sort-Object Name)
    if ($files.Count -ne 29) { throw 'Incomplete recorder stack' }
    foreach ($file in $files) {
        git -C $Source apply --index --whitespace=nowarn $file.FullName
        Write-Host "Applied $($file.Name)"
    }
} else {
    $targets = @{
            'f8361a1e7cbe3b96eefe4832936f0a24a248fc5b' = $order.withReserveSlots
            '4cd8e9e8f6a0495d8367dd8d538c22cd8300fa5e' = 'a876dcd36c67a00924b96449be0a10c6ac0baa59'
            '253e36a2e2534b3d127c167d7082111892524aa1' = 'a1620d5a84d3fccd67242ba27d055853a98efda2'
            '0ff84a606ce82918e64be09ec390cbdc324782d9' = 'aaa48e6fbfff8f0f49d1e5aec4e53657576c2ffa'
            'cb5af7884087f4818a03808ceb1ae8629149481b' = '7051ab4234f51309e5f2842e67ced543c99241b1'
            '0097e22a2c88ff33450e526b83a30e95a1e11e1d' = 'ed6b51767c8dff0b49f43e99160c203ba24d186f'
            'd7097324afea0dc26f53eae72cfbd6769b9e09b6' = 'ddfc4292d6a44cd03875429a32683116a82573fb'
            '269fa403fdf400031d8bc88469e64534df88928c' = '098cc5b86e277c683fa300e71d22484090e9368d'
            'c5c3a495702bd719c5f7c06a540d9db63ff90b25' = 'cd4099fb1199ba365e589241f4893b23f69f88dc'
            '692379004740509b92e091519c4b6d7e8178ac2d' = 'f51a79d9539a2f003d18ab2eedf9e9397ed6aaa3'
    }
    $skip = @()
    if ($first) {
        # These sources are already installed by the recorder series.
        $skip = '--exclude=crates/larp-recorder/*','--exclude=crates/larp-gpu/src/cpusample*'
    }
    git -C $Source apply --index @skip "$PSScriptRoot/../patches/recorder/compat-standalone/integration.patch"
    # The checked-in Rust workspace is the editable reference. Reject a stale
    # bridge before compiling, even when the old patch still applies cleanly.
    $reference = (Resolve-Path "$PSScriptRoot/../crates/larp-recorder").Path
    $inputs = @((Get-Item "$reference/Cargo.toml")) + @(Get-ChildItem "$reference/src" -Recurse -File)
    $staged = @(git -C $Source ls-files -- 'crates/larp-recorder')
    if ($staged.Count -ne $inputs.Count) { throw 'Recorder file inventory differs' }
    foreach ($file in $inputs) {
        $name = [IO.Path]::GetRelativePath($reference, $file.FullName).Replace('\','/')
        $target = Join-Path $Source "crates/larp-recorder/$name"
        if ([IO.File]::ReadAllText($file.FullName).ReplaceLineEndings() -cne [IO.File]::ReadAllText($target).ReplaceLineEndings()) {
            throw "Recorder source differs from integration patch: $name"
        }
    }
}
$production = Get-Content "$PSScriptRoot/../configuration/production.json" -Raw | ConvertFrom-Json -AsHashtable
function Add-ProductionPatch([string]$Name, [switch]$Original) {
    $item = $production[$Name]
    if (!$item -or $item.commit -cnotmatch '^[0-9a-f]{40}$') { throw "Invalid production revision for $Name" }
    $folder = if ($item.pr) { "$($item.source)-$($item.pr)/$($item.commit)" } else { $item.commit }
    $root = "$PSScriptRoot/../patches/prod/$folder"
    $file = "$root/$Name.patch"
    if ((Get-FileHash -LiteralPath $file).Hash -ne $item.sha256) { throw "Original patch mismatch for $Name" }
    if ($item.adapter -and !$Original) {
        $file = "$root/$($item.adapter)"
        if ((Get-FileHash -LiteralPath $file).Hash -ne $item.adapterSha256) { throw "Adapter mismatch for $Name" }
    }
    git -C $Source apply --index $file
}
function Assert-Stage([string]$tree, [string]$stage) {
    if (!$LegacyRecorder) {
        if (!$targets.ContainsKey($tree)) { throw "Unknown recorder stage $stage" }
        $tree = $targets[$tree]
    }
    if ((git -C $Source write-tree) -cne $tree) { throw "$stage tree mismatch" }
}
# The historical upload patch has the reserve startup call in its context.
# Restore that preimage for production stages only. Legacy already contains it.
if (!$LegacyRecorder) {
    if ((git -C $Source write-tree) -cne $order.integrated) { throw 'Recorder tree mismatch' }
    if (!($FreshObjectUploads -or $FirstSweepUploads -or $RayTracingTables -or $MipLock -or
          $MipReserve -or $RampSnapshot -or $ComputePriming -or $Baseline)) {
        git -C $Source diff --quiet
        Write-Host "Verified $($order.integrated)"
        return
    }
    Add-ProductionPatch 'mip-reserve-slots'
}
Assert-Stage $expected 'Recorder'
if ($Baseline) { $ComputePriming = $true }
if ($ComputePriming) { $RampSnapshot = $true }
if ($RampSnapshot) { $MipReserve = $true }
if ($MipReserve) { $MipLock = $true }
if ($MipLock) { $RayTracingTables = $true }
if ($RayTracingTables) { $FirstSweepUploads = $true }
if ($FreshObjectUploads -or $FirstSweepUploads) {
    # The modular recorder replaced two adjacent startup calls with one.
    Add-ProductionPatch 'fresh-object-uploads' -Original:$LegacyRecorder
    $expected = '4cd8e9e8f6a0495d8367dd8d538c22cd8300fa5e'
    Assert-Stage $expected 'Fresh upload'
}
if ($FirstSweepUploads) {
    Add-ProductionPatch 'first-sweep-uploads'
    $expected = '253e36a2e2534b3d127c167d7082111892524aa1'
    Assert-Stage $expected 'First sweep upload'
}
if ($RayTracingTables) {
    Add-ProductionPatch 'pr-768'
    $expected = '0ff84a606ce82918e64be09ec390cbdc324782d9'
    Assert-Stage $expected 'Live table'
    Add-ProductionPatch 'pr-6124'
    $expected = 'cb5af7884087f4818a03808ceb1ae8629149481b'
    Assert-Stage $expected 'Shared buffer'
}
if ($MipLock) {
    Add-ProductionPatch 'pr-6276'
    $expected = '0097e22a2c88ff33450e526b83a30e95a1e11e1d'
    Assert-Stage $expected 'Mip read allocation'
}
if ($MipReserve) {
    Add-ProductionPatch 'mip-reserve'
    $expected = 'd7097324afea0dc26f53eae72cfbd6769b9e09b6'
    Assert-Stage $expected 'Mip reserve'
}
if ($RampSnapshot) {
    Add-ProductionPatch 'ramp-snapshot'
    $expected = '269fa403fdf400031d8bc88469e64534df88928c'
    Assert-Stage $expected 'Colour ramp snapshot'
}
if ($ComputePriming) {
    Add-ProductionPatch 'compute-priming'
    $expected = 'c5c3a495702bd719c5f7c06a540d9db63ff90b25'
    Assert-Stage $expected 'Compute priming'
}
if ($Baseline) {
    Add-ProductionPatch 'pr-1780'
    $expected = '692379004740509b92e091519c4b6d7e8178ac2d'
    Assert-Stage $expected 'RT preparation'
}
if (!$LegacyRecorder) { $expected = $targets[$expected] }
git -C $Source diff --quiet
Write-Host "Verified $expected"
