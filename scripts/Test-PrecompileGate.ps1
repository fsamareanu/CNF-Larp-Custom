#Requires -Version 7.4
# Check both launcher outcomes under Windows PowerShell without starting LARP.
param([Parameter(Mandatory)][string]$Output)
$ErrorActionPreference = 'Stop'
$Output = [IO.Path]::GetFullPath($Output, $PWD.Path)
$null = New-Item -ItemType Directory -Path $Output
$null = New-Item -ItemType Directory -Path "$Output/cache/pipelines","$Output/bin","$Output/logs","$Output/game folder"
foreach ($name in 'created-pipelines.bin','created-shaders.bin') {
    Set-Content -LiteralPath "$Output/cache/pipelines/$name" -Value 'test'
}
Copy-Item "$PSScriptRoot/Precompile-BeforePlay.ps1" "$Output/user.ps1"
Copy-Item "$PSScriptRoot/../configuration/user.env" "$Output/user.env"
@'
$ErrorActionPreference = 'Stop'
$here = $PSScriptRoot
$bin = Join-Path $here 'bin'
$logs = Join-Path $here 'logs'
$gameDir = Join-Path $here 'game folder'
$title = Join-Path $gameDir 'title.exe'
$env:LARP_CACHE_DIR = Join-Path $here 'cache'
Get-ChildItem Env:LARP_* | Where-Object Name -ne LARP_CACHE_DIR | ForEach-Object { Remove-Item "Env:$($_.Name)" }
foreach ($line in Get-Content "$here/user.env") {
    if ($line -match '^(LARP_\w+)=(.+)$') { Set-Item "Env:$($Matches[1])" $Matches[2] }
}
function Start-Process {
    param($FilePath,$WorkingDirectory,$ArgumentList,[switch]$NoNewWindow,[switch]$PassThru,[switch]$Wait,$RedirectStandardError)
    if (!$Wait -or !$PassThru -or $FilePath -ne "$bin\larp.exe" -or
        $ArgumentList -ne ('precompile --if-needed --progress "' + (Join-Path $gameDir 'MicrosoftGame.config') + '"')) { throw 'Incorrect precompile command' }
    [pscustomobject]@{ExitCode = $result}
}
$result = [int]$args[0]
try { . "$here/user.ps1" } catch { exit 4 }
exit 0
'@ | Set-Content "$Output/test.ps1"
$PSNativeCommandUseErrorActionPreference = $false
foreach ($code in 0,7) {
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$Output/test.ps1" $code
    if ($LASTEXITCODE -ne [int]($code -ne 0)) { throw "Unexpected launcher result for $code" }
}
# A simulated failing precompile distinguishes a required call from a skipped one.
foreach ($value in '', '   ', ' all ', 'used', '0', 'off') {
    Set-Content "$Output/user.env" $(if ($value) { "LARP_WARM=$value" } else { '# LARP_WARM=all' })
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$Output/test.ps1" 7
    $expected = [int]($value.Trim() -cin '', 'all')
    if ($LASTEXITCODE -ne $expected) { throw "Unexpected precompile result for '$value'" }
}
'Precompile success, failure, implicit default and opt-outs passed'
