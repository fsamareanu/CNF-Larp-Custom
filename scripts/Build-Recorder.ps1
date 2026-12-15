#Requires -Version 7.4
# Reuse only tools from this output, with the same compiler, inputs and executable bytes.
[CmdletBinding()]
param([Parameter(Mandatory)][string]$Output, [switch]$Test)
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
$tools = Join-Path $Output 'bin/recorder'
[IO.Directory]::CreateDirectory($tools) | Out-Null
$ledger = Join-Path $Output 'validation'
[void][IO.Directory]::CreateDirectory($ledger)
$inputs = @(rustc -Vv) + @($PSScriptRoot, (Get-FileHash $PSCommandPath).Hash)
foreach ($file in Get-ChildItem -LiteralPath $PSScriptRoot -File -Filter 'recorder_*' | Sort-Object Name) {
    $inputs += "$($file.Name) $((Get-FileHash -LiteralPath $file.FullName).Hash)"
}
function Build-Tool([string]$Name, [string]$Option) {
    $exe = Join-Path $tools "$Name.exe"
    $receipt = Join-Path $ledger "$Name.sha256"
    $key = ($inputs + $Option) -join [char]10
    if ((Test-Path -LiteralPath $exe) -and (Test-Path -LiteralPath $receipt)) {
        $actual = (Get-FileHash -LiteralPath $exe).Hash
        if ([IO.File]::ReadAllText($receipt) -ceq "$key $actual") {
            Write-Host "Reused verified $Name"
            return
        }
    }
    rustc --edition 2024 $Option "$PSScriptRoot/recorder_inspect.rs" -o $exe
    [IO.File]::WriteAllText($receipt, "$key $((Get-FileHash -LiteralPath $exe).Hash)")
}
Build-Tool 'recorder-inspect' '-O'
if ($Test) {
    Build-Tool 'recorder-tests' '--test'
    & "$tools/recorder-tests.exe"
}
