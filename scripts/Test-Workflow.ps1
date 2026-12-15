#Requires -Version 7.4
# No runtime data needed. Use a new output directory for each invocation.
param([Parameter(Mandatory)][string]$Output)
$ErrorActionPreference = 'Stop'
$Output = [IO.Path]::GetFullPath($Output, $PWD.Path)
[void](New-Item -ItemType Directory -Path $Output)
function Expect-Rejection([scriptblock]$Action, [string]$Reason) {
    try { & $Action } catch {
        if ($_.Exception.Message -like "*$Reason*") { return }
        throw
    }
    throw "Expected rejection for $Reason"
}
$copy = "$PSScriptRoot/Copy-WarmSeed.ps1"
$seed = "$Output/seed"
$identity = "$Output/target.json"
[void][IO.Directory]::CreateDirectory("$seed/cache/shards")
$profile = @{adapter='test';driver='a';backend='d3d12';pix='off';translation='a'*64;pipeline='b'*64;replacements='c'*64}
$profile | ConvertTo-Json | Set-Content "$seed/identity.json"
Set-Content "$seed/cache/shards/item" 'original'
foreach ($key in $profile.Keys) {
    $wrong = $profile.Clone()
    $wrong[$key] = 'different'
    $wrong | ConvertTo-Json | Set-Content $identity
    Expect-Rejection { & $copy -Seed $seed -Identity $identity -Output "$Output/unused" } "rejected for $key"
}
$profile | ConvertTo-Json | Set-Content $identity
& $copy -Seed $seed -Identity $identity -Output "$Output/copy"
Set-Content "$Output/copy/cache/shards/item" 'edited'
if ((Get-Content "$seed/cache/shards/item") -cne 'original') { throw 'Shared mutable cache file' }
Expect-Rejection { & $copy -Seed $seed -Identity $identity -Output "$Output/copy" } 'new isolated destination'
Expect-Rejection { & "$PSScriptRoot/../Build.ps1" -ResumeFrom $seed -Series RecorderDilihPerformance -Output "$Output/invalid" } 'only for source-only'
$build = "$PSScriptRoot/Build-Recorder.ps1"
& $build -Output "$Output/tools"
$tool = "$Output/tools/bin/recorder/recorder-inspect.exe"
$time = (Get-Item $tool).LastWriteTimeUtc
& $build -Output "$Output/tools"
if ($time -ne (Get-Item $tool).LastWriteTimeUtc) { throw 'Unexpected rebuild' }
[IO.File]::WriteAllText($tool, 'test corruption')
& $build -Output "$Output/tools"
if ((Get-Item $tool).Length -le 15) { throw 'Damaged tool reused' }
if ((Get-Content "$Output/tools/validation/recorder-inspect.sha256" -Tail 1) -notlike "*$((Get-FileHash $tool).Hash)") { throw 'Tool hash not refreshed' }
Write-Host 'Verified cache separation, input rejection and recorder reuse.'
