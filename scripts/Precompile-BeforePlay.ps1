# Copy to user.ps1 beside options.ini in an existing private Series X package.
# The shipped launcher dot-sources this after user.env, before starting the title.
# It catches thrown errors and continues, so explicitly exit on any failure.
try {
    & {
        $ErrorActionPreference = 'Stop'
        # Match the performance executable when user.env leaves the policy unset.
        $warm = ([string]$env:LARP_WARM).Trim()
        if ($warm -and $warm -cne 'all') { return }
        if ($env:LARP_CACHE_LISTS_ON_UPDATE -eq 'trim') {
            throw 'Full preparation requires the normal untrimmed pipeline catalog.'
        }
        $exe = Join-Path $bin 'larp.exe'
        $catalog = Join-Path $env:LARP_CACHE_DIR 'pipelines'
        foreach ($name in 'created-pipelines.bin','created-shaders.bin') {
            if ((Get-Item -LiteralPath (Join-Path $catalog $name)).Length -eq 0) {
                throw "Empty pipeline catalog input $name"
            }
        }
        $report = Join-Path $logs 'precompile.log'
        Write-Host "Preparing all catalogued pipelines and their shaders. Details in $report"
        # The manifest selects the title settings. The catalog supplies actual shader
        # references. A separate scan of unrelated containers can fail before PSO work.
        $manifest = Join-Path $gameDir 'MicrosoftGame.config'
        $arguments = 'precompile --if-needed --progress "' + $manifest + '"'
        $job = Start-Process -FilePath $exe -WorkingDirectory $here -ArgumentList $arguments -NoNewWindow -PassThru -Wait -RedirectStandardError $report
        if ($job.ExitCode -ne 0) { throw "Precompile exited $($job.ExitCode). See $report" }
    }
} catch {
    [Console]::Error.WriteLine("Launch cancelled. $($_.Exception.Message)")
    # A plain exit only returns from a dot-sourced file on Windows PowerShell.
    # The Series X command file owns this dedicated launcher process.
    [Environment]::Exit(1)
}
