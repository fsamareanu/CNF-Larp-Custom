# Explicit opt-in only. This generates the same input schedule as the benchmark.
# Run only against an isolated fixture with a disposable save.
param([Parameter(Mandatory)][string]$Runtime)
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path -LiteralPath $Runtime).Path
if (!(Test-Path "$root/bin/larp.exe") -or (Test-Path "$root/user.ps1") -or (Test-Path "$root/story.input")) {
    throw 'Expected an unused benchmark package'
}
$envFile = Join-Path $root 'user.env'
$original = [IO.File]::ReadAllText($envFile)
if ($original -match '(?im)^\s*LARP_INPUT_SCRIPT\s*=') {
    throw 'user.env already defines LARP_INPUT_SCRIPT'
}
$lines = @('9s press B 250')
foreach ($second in @(12,34,55,90,130,180,240) + @(300..3300 | Where-Object { $_ % 30 -eq 0 })) {
    $lines += "$($second)s press A 550", "$($second+2)s press A 550"
}
$lines | Set-Content "$root/story.input" -Encoding ascii
# The launcher reads literal values before starting the executable in bin.
$separator = if ($original.Length -and !$original.EndsWith("`n")) { "`r`n" } else { '' }
[IO.File]::AppendAllText($envFile, "${separator}LARP_INPUT_SCRIPT=$root\story.input`r`n")
