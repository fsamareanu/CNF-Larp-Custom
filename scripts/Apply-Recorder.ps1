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
    $files = @(Get-ChildItem "$PSScriptRoot/../patches/recorder/legacy" -File -Filter '*.patch' | Sort-Object Name)
    if ($files.Count -ne 29) { throw 'Incomplete recorder stack' }
    foreach ($file in $files) {
        git -C $Source apply --index --whitespace=nowarn $file.FullName
        Write-Host "Applied $($file.Name)"
    }
} else {
    $targets = @{
            'f8361a1e7cbe3b96eefe4832936f0a24a248fc5b' = '40f57b15792130d639c805cca6a845457fb38346'
            '4cd8e9e8f6a0495d8367dd8d538c22cd8300fa5e' = 'bdd935b40c9b4242081d9813a60ffaed7aab7d15'
            '253e36a2e2534b3d127c167d7082111892524aa1' = '360c17b8d2312d2a8abbac84e21778d08e467e02'
            '0ff84a606ce82918e64be09ec390cbdc324782d9' = 'fb4a76540f3ddef40c98f3a0c0af36ff2e41395f'
            'cb5af7884087f4818a03808ceb1ae8629149481b' = '6c1df10d05bc1b08d2469ed1eecf896e1eaa43ee'
            '0097e22a2c88ff33450e526b83a30e95a1e11e1d' = 'defe6f780ff44f5ea922f1d878a65797ca4b666b'
            'd7097324afea0dc26f53eae72cfbd6769b9e09b6' = 'c804d0f7d6ab3905d2c73e79023cc8d4caf6a2eb'
            '269fa403fdf400031d8bc88469e64534df88928c' = '9463c2d68d9b251fc2248bf7b88950a16a5372df'
            'c5c3a495702bd719c5f7c06a540d9db63ff90b25' = '31aff5f5879eacbe92ce6c683e176c1c45831758'
            '692379004740509b92e091519c4b6d7e8178ac2d' = '741b5dbeb1fb5a07173a35642f74c106d0038e2c'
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
