param([string]$Output,[string]$BaseZip,[string]$RuntimeZip)
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
$runtime = Join-Path $Output 'runtime'
$bin = Join-Path $runtime 'bin'
$tables = Join-Path $runtime 'cache/pipelines'
$extract = Join-Path $Output 'external'
[IO.Compression.ZipFile]::ExtractToDirectory($RuntimeZip,$extract)
$release = Join-Path $extract 'dilih-stable'
New-Item -ItemType Directory $bin,$tables | Out-Null
# Keep license notices and the exact shader variants. Do not ship a second executable
# or the automatic CPU selector, which could silently run the vendor v3 build.
foreach ($item in Get-ChildItem "$release/bin" -Force) {
    if ($item.Name -notin 'larp.exe','larp-v3.exe','BUILD.txt','SOURCE-OFFER.txt') {
        Copy-Item -LiteralPath $item.FullName -Destination $bin -Recurse
    }
}
Copy-Item "$release/LICENSE","$release/CREDITS.md" -Destination $runtime
$zip = [IO.Compression.ZipFile]::OpenRead($BaseZip)
try {
    foreach ($file in 'bin/launch.ps1','bin/configure.ps1','options.ini','controls.example.ini','series-x.cmd','configure.cmd') {
        $entry = $zip.GetEntry("Larp/$file")
        if (!$entry) { throw "Missing $file" }
        [IO.Compression.ZipFileExtensions]::ExtractToFile($entry,(Join-Path $runtime $file))
    }
    # Keep the default view-heap variant only. DILIH takes precedence on collisions.
    $water = '1aa247ed3653b616.compute.dxil'
    $extra = $zip.GetEntry("Larp/bin/shader-replace/$water")
    if (!$extra) { throw 'Missing default water shader' }
    $waterPath = Join-Path $bin "shader-replace/$water"
    if (Test-Path -LiteralPath $waterPath) { throw 'Unexpected donor overlap' }
    [IO.Compression.ZipFileExtensions]::ExtractToFile($extra,$waterPath)
    if ((Get-FileHash -LiteralPath $waterPath).Hash -ne '390FFEC10220D516BFD2AA332AD335EF0F5F6582A26103CC7EA283ABB41088C7') {
        throw 'Wrong water shader variant'
    }
} finally { $zip.Dispose() }
Copy-Item "$Output/target/release/larp.exe" -Destination $bin
# Supply the release tables using the runtime's supported cache-folder override.
node "$PSScriptRoot/Tables.cjs" "$release/bin/larp.exe" $tables
if ((Get-ChildItem "$bin/shader-replace" -File -Filter '*.dxil').Count -ne 135) { throw 'Incomplete shader set' }
$shaderFiles = Get-ChildItem "$bin/shader-replace" -File | Where-Object Name -ne $water | Sort-Object Name
$hashes = ($shaderFiles | Get-FileHash).Hash -join ','
$digest = [Security.Cryptography.SHA256]::HashData([Text.Encoding]::ASCII.GetBytes($hashes))
if ($shaderFiles.Count -ne 203 -or [Convert]::ToHexString($digest) -ne '95EBB1E3ADEDBC0D7B13348A172DCF809103EE4A661100B664793A4859D81FC2') {
    throw 'Replacement shader or sidecar checksum mismatch'
}
$settings = @(Get-ChildItem "$release/data" -Recurse -Filter settings.ini)
if ($settings.Count -ne 1) { throw 'Ambiguous settings folder' }
$profile = Join-Path $runtime "data/$($settings[0].Directory.Name)"
New-Item -ItemType Directory $profile | Out-Null
# All other settings used the default value in the comparison.
'shadow_soft_shadows = high' | Set-Content "$profile/settings.ini" -Encoding ascii
'recommend_prompt = done' | Set-Content "$profile/menu_style.ini" -Encoding ascii
$lines = Get-Content "$PSScriptRoot/../configuration/benchmark.env"
[IO.File]::WriteAllText("$runtime/user.env", ($lines -join "`n") + "`r`n", [Text.Encoding]::ASCII)
foreach ($file in 'launch.ps1','configure.ps1') {
    $null = [scriptblock]::Create((Get-Content "$bin/$file" -Raw))
}
$lock = Get-Content "$PSScriptRoot/../configuration/runtime.json" -Raw | ConvertFrom-Json
foreach ($entry in $lock) {
    if ((Get-FileHash -LiteralPath "$runtime/$($entry.path)").Hash -ne $entry.sha256) {
        throw "Runtime mismatch at $($entry.path)"
    }
}
Get-ChildItem $runtime -Recurse -File | Sort-Object FullName | ForEach-Object {
    $relative = [IO.Path]::GetRelativePath($runtime,$_.FullName)
    '{0}  {1}' -f (Get-FileHash -LiteralPath $_.FullName).Hash,$relative
} | Set-Content "$Output/SHA256SUMS.txt"
Write-Host "Built $bin/larp.exe. No game has been started."
