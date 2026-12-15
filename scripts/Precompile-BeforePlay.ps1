# Copy to user.ps1 beside options.ini in an existing private Series X package.
# The shipped launcher dot-sources this after user.env, before starting the title.
# It catches thrown errors and continues, so explicitly exit on any failure.
try {
    & {
        $ErrorActionPreference = 'Stop'
        if ($env:LARP_CHUNKS -ne '0' -or $env:LARP_WARM -ne 'all' -or
            ($env:LARP_KEEP_GRAPHICS_PIPELINES -and $env:LARP_KEEP_GRAPHICS_PIPELINES -ne '0') -or $env:LARP_CACHE_LISTS_ON_UPDATE -eq 'trim') {
            throw 'Check the full preparation settings in user.env.'
        }
        $exe = Join-Path $bin 'larp.exe'
        $catalog = Join-Path $env:LARP_CACHE_DIR 'pipelines'
        foreach ($name in 'created-pipelines.bin','created-shaders.bin') {
            if ((Get-Item -LiteralPath (Join-Path $catalog $name)).Length -eq 0) {
                throw "Empty pipeline catalog input $name"
            }
        }
        $report = Join-Path $logs 'precompile.log'
        Write-Host "Preparing local shaders and all catalogued pipelines. Details in $report"
        # Scan the archive, executable and runtime libraries. Include the manifest for
        # title-specific options without rescanning unrelated multi-GB content packs.
        $inputs = @($title, (Join-Path $gameDir 'shaders.rpf'), (Join-Path $gameDir 'MicrosoftGame.config'))
        $inputs += @(Get-ChildItem -LiteralPath $gameDir -Filter '*.dll' -File | Sort-Object Name | Select-Object -ExpandProperty FullName)
        $arguments = 'precompile --if-needed --progress "' + ($inputs -join '" "') + '"'
        $job = Start-Process -FilePath $exe -WorkingDirectory $here -ArgumentList $arguments -NoNewWindow -PassThru -Wait -RedirectStandardError $report
        if ($job.ExitCode -ne 0) { throw "Precompile exited $($job.ExitCode). See $report" }
    }
} catch {
    [Console]::Error.WriteLine("Launch cancelled. $($_.Exception.Message)")
    # A plain exit only returns from a dot-sourced file on Windows PowerShell.
    # The Series X command file owns this dedicated launcher process.
    [Environment]::Exit(1)
}
