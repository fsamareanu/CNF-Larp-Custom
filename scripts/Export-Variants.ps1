#Requires -Version 7.4
param(
    [Parameter(Mandatory)][string]$Runtime,
    [Parameter(Mandatory)][string]$Output
)
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
$Output = [IO.Path]::GetFullPath($Output,$PWD.Path)
if (Test-Path -LiteralPath $Output) { throw 'Use a new output directory' }
$shaders = Join-Path (Resolve-Path $Runtime).Path 'bin/shader-replace'
$files = @(Get-ChildItem -LiteralPath $shaders -File |
    Where-Object Name -Match '^[0-9a-f]{16}\.(compute|pixel)\.(leaf|atlas|lamp|hdr|novig)\.dxil$')
if ($files.Count -ne 49) { throw 'Expected the 49 release variants' }
$compiler = (Get-Command dxc.exe -CommandType Application | Select-Object -First 1).Source
$cl = (Get-Command cl.exe -CommandType Application | Select-Object -First 1).Source
$src = Join-Path $Output 'source'
$check = Join-Path $Output 'validation'
New-Item -ItemType Directory $src,$check | Out-Null
function Read-Program([string]$File) {
    # The container hash changes on reassembly. Keep every instruction,
    # binding, metadata record and other diagnostic comment in the comparison.
    [regex]::Replace([IO.File]::ReadAllText($File), '(?m)^; shader hash: [0-9a-f]+\r?$', '')
}
Push-Location $check
try {
    & $cl /nologo /EHsc /W4 /std:c++17 "$PSScriptRoot/Assemble.cpp" dxcompiler.lib
    $rows = foreach ($file in $files) {
        $ll = Join-Path $src "$($file.BaseName).ll"
        $binary = Join-Path $check $file.Name
        $again = Join-Path $check "$($file.BaseName).ll"
        & $compiler -dumpbin $file.FullName > $ll
        & "$check/Assemble.exe" $ll $binary
        & $compiler -dumpbin $binary > $again
        if ((Read-Program $ll) -cne (Read-Program $again)) { throw "Round trip changed $($file.Name)" }
        [pscustomobject]@{
            Variant=$file.BaseName
            Original=(Get-FileHash $file.FullName).Hash
            Assembly=(Get-FileHash $ll).Hash
            Rebuilt=(Get-FileHash $binary).Hash
        }
    }
    $rows | Export-Csv "$Output/verified.csv" -NoTypeInformation
    Write-Host "Verified $($rows.Count) variants. Textual DXIL assembly is in $src"
} finally { Pop-Location }
