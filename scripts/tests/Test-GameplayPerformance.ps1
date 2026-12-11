#Requires -Version 5.1
[CmdletBinding(DefaultParameterSetName = 'Play')]
param(
    [Parameter(Mandatory, ParameterSetName = 'Play')][string]$WorkspaceRoot,
    [Parameter(Mandatory, ParameterSetName = 'Play')][string]$InstallRoot,
    [Parameter(Mandatory, ParameterSetName = 'Play')][string]$Executable,
    [Parameter(ParameterSetName = 'Play')][string]$ShaderPack,
    [Parameter(ParameterSetName = 'Play')][string]$Fixture,
    [Parameter(ParameterSetName = 'Play')][ValidateRange(1, 5)][int]$Runs = 2,
    [Parameter(Mandatory, ParameterSetName = 'Validate')][switch]$ValidateOnly
)

$ErrorActionPreference = 'Stop'
$Invariant = [Globalization.CultureInfo]::InvariantCulture
$FramePattern = '(?m)^(?<utc>\d{4}-\d\d-\d\dT[\d:.]+Z)[^\r\n]*?base frame intervals us: (?<times>\d+(?:,\d+)+)'
$WorldPattern = '(?m)^(?<utc>\d{4}-\d\d-\d\dT[\d:.]+Z)[^\r\n]*?DLSS: feature made'
$Floor = 700GB
$RouteSeconds = 300
$SettleSeconds = 5

function Remove-LarpAnsi([string]$Text) {
    $Text -replace '\x1b\[[0-9;]*m', ''
}

function Get-FrameMetrics([long[]]$Intervals) {
    if ($Intervals.Count -lt 1000) { throw 'At least 1,000 complete base-frame intervals are needed for 0.1% lows.' }
    if (@($Intervals.Where({ $_ -le 0 })).Count) { throw 'The capture contains a nonpositive frame time.' }
    $sorted = @($Intervals | Sort-Object)
    $slowestOne = [int][math]::Ceiling($sorted.Count * 0.01)
    $slowestTenth = [int][math]::Ceiling($sorted.Count * 0.001)
    $median = ($sorted[[math]::Floor(($sorted.Count - 1) / 2)] + $sorted[[math]::Floor($sorted.Count / 2)]) / 2.0
    $typical = 1000000.0 / $median
    $inBand = @($Intervals.Where({ $_ -ge (1000000.0 / 60) -and $_ -le (1000000.0 / 54) })).Count
    $below40 = @($Intervals.Where({ $_ -gt 25000 })).Count
    $below30 = @($Intervals.Where({ $_ -gt (1000000.0 / 30) })).Count
    $one = 1000000.0 / ($sorted | Select-Object -Last $slowestOne | Measure-Object -Average).Average
    $tenth = 1000000.0 / ($sorted | Select-Object -Last $slowestTenth | Measure-Object -Average).Average
    [pscustomobject]@{
        frames = $sorted.Count
        typical_fps = [math]::Round($typical, 3)
        fps_1_percent_low = [math]::Round($one, 3)
        fps_0_1_percent_low = [math]::Round($tenth, 3)
        percent_in_54_60 = [math]::Round(100.0 * $inBand / $sorted.Count, 3)
        frames_below_40 = $below40
        frames_below_30 = $below30
        p99_ms = $sorted[[math]::Ceiling($sorted.Count * 0.99) - 1] / 1000.0
        p999_ms = $sorted[[math]::Ceiling($sorted.Count * 0.999) - 1] / 1000.0
        longest_ms = $sorted[-1] / 1000.0
        typical_target_met = $typical -ge 54 -and $typical -le 60 -and $inBand -ge $sorted.Count * 0.90
        one_percent_target_met = $one -ge 40 -and $below40 -le $sorted.Count * 0.01
        tenth_percent_target_met = $tenth -ge 30 -and $below30 -le $sorted.Count * 0.001
    }
}

function Get-FrameRows([string]$Text, [DateTimeOffset]$World) {
    foreach ($batch in [regex]::Matches($Text, $FramePattern)) {
        $end = [DateTimeOffset]::Parse($batch.Groups['utc'].Value, $Invariant)
        $times = [long[]]($batch.Groups['times'].Value.Split(','))
        $remaining = [long]($times | Measure-Object -Sum).Sum
        foreach ($interval in $times) {
            $remaining -= $interval
            $relative = ($end - $World).TotalSeconds - $remaining / 1000000.0
            [pscustomobject]@{
                seconds_from_dlss = [math]::Round($relative, 6)
                interval_us = $interval
            }
        }
    }
}

function Get-WarningKey([string]$Message) {
    # The queue's addresses and fence values vary. Preserve them in the raw
    # log and use one count for this warning in the benchmark summary.
    if ($Message -like '*queues: a wait for a memory value was not met at a present; the queue runs on queue=*') {
        return ($Message -split ' queue=', 2)[0]
    }
    return $Message
}

if ($ValidateOnly) {
    $steady = [long[]](@(18000) * 2000)
    $good = Get-FrameMetrics $steady
    if (-not ($good.typical_target_met -and $good.one_percent_target_met -and $good.tenth_percent_target_met)) {
        throw 'Steady synthetic frames should pass.'
    }
    $steady[0] = 200000
    $bad = Get-FrameMetrics $steady
    if ($bad.one_percent_target_met -or $bad.tenth_percent_target_met -or $bad.longest_ms -ne 200) {
        throw 'The synthetic hitch was not scored correctly.'
    }
    $date = [DateTimeOffset]::Parse('2026-01-01T00:00:00Z', $Invariant)
    $probe = @('2026-01-01T00:00:02Z INFO base frame intervals us: 10000,20000' |
        ForEach-Object { Get-FrameRows $_ $date })
    if ($probe.Count -ne 2 -or $probe[0].seconds_from_dlss -ne 1.98 -or $probe[-1].interval_us -ne 20000) {
        throw 'Frame batch timestamps were not reconstructed correctly.'
    }
    $wait = 'larp_gpu::queue: queues: a wait for a memory value was not met at a present; the queue runs on'
    if ((Get-WarningKey "$wait queue=0x1234") -ne $wait -or (Get-WarningKey 'unexpected') -ne 'unexpected') {
        throw 'Warning grouping changed an actionable diagnostic.'
    }
    Write-Host 'Gameplay frame scoring and batch parsing checks passed.'
    return
}

function Assert-FreeSpace([string]$Path, [long]$ExtraBytes = 0) {
    $drive = [IO.DriveInfo]::new([IO.Path]::GetPathRoot($Path))
    if ($drive.AvailableFreeSpace -lt $Floor + $ExtraBytes) {
        throw "Insufficient free space on $($drive.Name) to preserve the 700 GiB floor."
    }
}

function Copy-FixtureTree([string]$Source, [string]$Destination, [switch]$OmitShaderPack) {
    $arguments = @($Source, $Destination, '/E', '/XJ', '/XJD', '/XJF', '/R:1', '/W:1', '/MT:16',
        '/NP', '/NFL', '/NDL', '/NJH', '/NJS')
    if ($OmitShaderPack) { $arguments += @('/XD', 'shader-replace') }
    & robocopy.exe @arguments | Out-Host
    if ($LASTEXITCODE -ge 8) { throw "Could not copy $Source (robocopy $LASTEXITCODE)." }
}

function Get-RunLog([string]$Log) {
    if (Test-Path -LiteralPath "$Log.err" -PathType Leaf) {
        $file = [IO.File]::Open("$Log.err", 'Open', 'Read', 'ReadWrite,Delete')
        $reader = [IO.StreamReader]::new($file)
        try { return Remove-LarpAnsi $reader.ReadToEnd() } finally { $reader.Dispose() }
    }
    if (Test-Path -LiteralPath $Log -PathType Leaf) {
        return Remove-LarpAnsi ([IO.File]::ReadAllText($Log))
    }
    return ''
}

function Find-FixtureGame([string]$FixtureExe) {
    Get-Process -Name larp -ErrorAction SilentlyContinue |
        Where-Object Path -IEQ $FixtureExe | Select-Object -First 1
}

function Stop-FixtureGame([string]$FixtureExe) {
    $game = Find-FixtureGame $FixtureExe
    if ($game -and -not $game.HasExited) {
        if (-not $game.CloseMainWindow() -or -not $game.WaitForExit(15000)) {
            if (-not $game.HasExited) { $game.Kill(); $game.WaitForExit() }
        }
    }
}

Add-Type -AssemblyName System.Drawing
Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class LarpGameplayWindow {
    [StructLayout(LayoutKind.Sequential)]
    public struct Rect { public int Left, Top, Right, Bottom; }
    [DllImport("user32.dll")]
    public static extern bool GetWindowRect(IntPtr window, out Rect rect);
    [DllImport("user32.dll")]
    public static extern bool IsIconic(IntPtr window);
    [DllImport("user32.dll")]
    public static extern bool PrintWindow(IntPtr window, IntPtr dc, uint flags);
    [DllImport("user32.dll")]
    public static extern bool SetProcessDPIAware();
    [DllImport("kernel32.dll")]
    public static extern uint SetThreadExecutionState(uint flags);
}
'@
[void][LarpGameplayWindow]::SetProcessDPIAware()

function Save-GameScreenshot([string]$FixtureExe, [string]$Destination) {
    $game = Find-FixtureGame $FixtureExe
    if (-not $game -or -not $game.Responding) { return $false }
    $window = $game.MainWindowHandle
    if ($window -eq [IntPtr]::Zero -or [LarpGameplayWindow]::IsIconic($window)) { return $false }
    $rect = New-Object LarpGameplayWindow+Rect
    if (-not [LarpGameplayWindow]::GetWindowRect($window, [ref]$rect)) { return $false }
    $bounds = [Drawing.Rectangle]::FromLTRB($rect.Left, $rect.Top, $rect.Right, $rect.Bottom)
    if ($bounds.Width -le 0 -or $bounds.Height -le 0) { return $false }
    $bitmap = [Drawing.Bitmap]::new($bounds.Width, $bounds.Height)
    try {
        $graphics = [Drawing.Graphics]::FromImage($bitmap)
        try {
            # Capture the game's rendered surface. A starting window can be
            # transparent, even in the foreground, so never sample the desktop.
            $dc = $graphics.GetHdc()
            try { if (-not [LarpGameplayWindow]::PrintWindow($window, $dc, 2)) { return $false } }
            finally { $graphics.ReleaseHdc($dc) }
        } finally { $graphics.Dispose() }
        $bitmap.Save($Destination, [Drawing.Imaging.ImageFormat]::Jpeg)
    } finally { $bitmap.Dispose() }
    return $true
}

$workspace = (Resolve-Path -LiteralPath $WorkspaceRoot).ProviderPath
$install = (Resolve-Path -LiteralPath $InstallRoot).ProviderPath
$binary = (Resolve-Path -LiteralPath $Executable).ProviderPath
if ($ShaderPack) { $ShaderPack = (Resolve-Path -LiteralPath $ShaderPack).ProviderPath }
$traceRoot = Join-Path $workspace 'build\larp-traces'
$fixtureRoot = Join-Path (Split-Path -Parent $workspace) 'larp-gameplay-fixtures'
Assert-FreeSpace $traceRoot 2GB
New-Item -ItemType Directory -Force -Path $traceRoot, $fixtureRoot | Out-Null
if ((Get-Item -LiteralPath $fixtureRoot).Attributes -band [IO.FileAttributes]::ReparsePoint) {
    throw 'The fixture root may not be a junction or symbolic link.'
}
if ($Fixture) {
    $fixturePath = (Resolve-Path -LiteralPath $Fixture).ProviderPath
    if ((Split-Path -Parent $fixturePath) -ine $fixtureRoot -or (Split-Path -Leaf $fixturePath) -notlike 'fixture-*') {
        throw 'The fixture must be a direct fixture-* child of the sibling larp-gameplay-fixtures directory.'
    }
} else {
    # LARP guards game-derived data against writes inside source checkouts.
    $fixturePath = Join-Path $fixtureRoot ('fixture-' + [Guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $fixturePath | Out-Null
}
if ((Get-Item -LiteralPath $fixturePath).Attributes -band [IO.FileAttributes]::ReparsePoint) {
    throw 'The test fixture may not be a junction or symbolic link.'
}
$fixtureCache = Join-Path $fixturePath 'cache'
# A new invocation uses a private cache unless a pre-seeded fixture is supplied.
New-Item -ItemType Directory -Force -Path $fixtureCache | Out-Null
if ((Get-Item -LiteralPath $fixtureCache).Attributes -band [IO.FileAttributes]::ReparsePoint) {
    throw 'The fixture cache may not be a junction or symbolic link.'
}
if (Get-Process -Name larp -ErrorAction SilentlyContinue) { throw 'Close existing LARP sessions before benchmarking.' }

$route = Join-Path $PSScriptRoot 'series-x-story.input'
$buildHash = (Get-FileHash -LiteralPath $binary -Algorithm SHA256).Hash
$routeHash = (Get-FileHash -LiteralPath $route -Algorithm SHA256).Hash
$installLauncher = Join-Path $install 'bin\launch.ps1'
$template = [IO.File]::ReadAllText($installLauncher)
$anchor = '(?m)^\$logs = Join-Path \$here ''logs''\r?$'
if ([regex]::Matches($template, $anchor).Count -ne 1) {
    throw 'The fixture launcher needs the CNF layout with a single logs path declaration.'
}
$overrides = @'
# Automated gameplay fixture. The installed launcher and user settings remain outside this tree.
$env:LARP_INPUT_SCRIPT = Join-Path $here 'story.input'
$env:LARP_LOG = 'info'
$env:LARP_LOG_FRAME_INTERVALS = '1'
$env:LARP_UPSCALER = 'dlss'
$env:LARP_UPSCALER_SCALE = 'performance'
$env:LARP_FRAME_RATE = '60'
$env:LARP_DISPLAY_MODE = 'windowed'
$env:LARP_HDR = '0'
$env:LARP_FRAME_GENERATION = 'off'
$env:LARP_DLSS_NR = '0'
$env:LARP_CARD_TIMES = '0'
$env:LARP_DRIVER_CACHE_QUIET = '0'
$env:LARP_MFG_UNLOCKER = '0'
'@
$template = [regex]::Replace($template, $anchor, [Text.RegularExpressions.MatchEvaluator]{
    param($match)
    $overrides + [Environment]::NewLine + $match.Value
})
$scriptErrors = $null
$tokens = $null
$null = [Management.Automation.Language.Parser]::ParseInput($template, [ref]$tokens, [ref]$scriptErrors)
if ($scriptErrors.Count) { throw "Fixture launcher syntax failed: $scriptErrors" }

$allPassed = $true
for ($run = 1; $run -le $Runs; $run++) {
    Assert-FreeSpace $traceRoot 2GB
    $stamp = [DateTime]::UtcNow.ToString('yyyyMMddTHHmmssfffZ')
    $result = Join-Path $traceRoot "$stamp-story-$run"
    $gameRoot = Join-Path $fixturePath "run-$stamp"
    $screenshots = Join-Path $workspace "build\screenshots\$stamp-story-$run"
    New-Item -ItemType Directory -Path $result, $gameRoot, $screenshots -Force | Out-Null
    try {
        Copy-FixtureTree (Join-Path $install 'bin') (Join-Path $gameRoot 'bin') -OmitShaderPack
        Copy-FixtureTree (Join-Path $install 'data') (Join-Path $gameRoot 'data')
        $pack = if ($ShaderPack) { $ShaderPack } else { Join-Path $install 'bin\shader-replace' }
        if (Test-Path -LiteralPath $pack -PathType Container) {
            Copy-FixtureTree $pack (Join-Path $gameRoot 'bin\shader-replace')
        }
        Copy-Item -LiteralPath (Join-Path $install 'game-dir.txt'), (Join-Path $install 'options.ini') -Destination $gameRoot
        $fixtureExe = Join-Path $gameRoot 'bin\larp.exe'
        $launcher = Join-Path $gameRoot 'bin\launch.ps1'
        Copy-Item -LiteralPath $binary -Destination $fixtureExe -Force
        Copy-Item -LiteralPath $route -Destination (Join-Path $gameRoot 'story.input')
        if ((Get-FileHash -LiteralPath $fixtureExe).Hash -ne $buildHash) { throw 'Fixture executable checksum mismatch.' }
        $template.Replace("Join-Path `$here 'cache'", "'" + $fixtureCache.Replace("'", "''") + "'") |
            Set-Content -LiteralPath $launcher -Encoding UTF8
        $log = Join-Path $gameRoot 'logs\play.log'
        $start = [DateTimeOffset]::UtcNow
        Write-Host "Run $run/$Runs. Watching the fixture play.log in $gameRoot."
        $windowsPowerShell = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
        $wrapper = Start-Process -FilePath $windowsPowerShell -ArgumentList (
            '-NoProfile -ExecutionPolicy Bypass -File "{0}"' -f $launcher
        ) -WorkingDirectory $gameRoot -PassThru -RedirectStandardOutput (Join-Path $result 'launcher.stdout.log') `
            -RedirectStandardError (Join-Path $result 'launcher.stderr.log')
        $world = $null
        $lastProgress = $start
        $seenDiagnostics = 0
        $seenWarningKeys = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
        $nextScreenshot = 0
        $nextWarmupScreenshot = $start
        $inputUnlocked = $false
        $missedScreenshots = [Collections.Generic.List[int]]::new()
        # Prevent the display from sleeping while this PowerShell thread monitors the game.
        [void][LarpGameplayWindow]::SetThreadExecutionState([uint32]2147483651)
        try {
            while (-not $wrapper.HasExited) {
                Assert-FreeSpace $traceRoot
                $now = [DateTimeOffset]::UtcNow
                $text = Get-RunLog $log
                $diagnostics = [regex]::Matches($text, '(?m)^\S+\s+(?:WARN|ERROR)\b[^\r\n]*')
                for ($i = $seenDiagnostics; $i -lt $diagnostics.Count; $i++) {
                    $line = $diagnostics[$i].Value
                    $key = Get-WarningKey ($line -replace '^\S+\s+', '')
                    if ($line -match '\sERROR\s' -or $seenWarningKeys.Add($key)) { Write-Host $line }
                }
                $seenDiagnostics = $diagnostics.Count
                if (-not $inputUnlocked -and $text -match 'the title has its input') {
                    $inputUnlocked = $true
                    Write-Host 'Pipeline input hold cleared. The built-in script can now press A.'
                }
                if (-not $world -and $now -ge $nextWarmupScreenshot) {
                    $name = 'warmup-{0:D3}s.jpg' -f [int](($now - $start).TotalSeconds)
                    try {
                        if (Save-GameScreenshot $fixtureExe (Join-Path $screenshots $name)) {
                            $nextWarmupScreenshot = $now.AddSeconds(30)
                        } else {
                            $nextWarmupScreenshot = $now.AddSeconds(2)
                        }
                    } catch {
                        Write-Warning "Could not capture the warmup window. $_"
                        $nextWarmupScreenshot = $now.AddSeconds(30)
                    }
                }
                if (-not $world) {
                    $marker = [regex]::Match($text, $WorldPattern)
                    if ($marker.Success) {
                        $world = [DateTimeOffset]::Parse($marker.Groups['utc'].Value, $Invariant)
                        Write-Host 'DLSS initialized. Measuring the unattended story for five minutes.'
                    } elseif (($now - $start).TotalMinutes -ge 15) {
                        throw 'The fixture did not reach the DLSS gameplay checkpoint within 15 minutes.'
                    }
                }
                if ($world -and $now -ge $world.AddSeconds($RouteSeconds)) {
                    $lastBatch = [regex]::Match($text, $FramePattern, [Text.RegularExpressions.RegexOptions]::RightToLeft)
                    if ($lastBatch.Success -and [DateTimeOffset]::Parse($lastBatch.Groups['utc'].Value, $Invariant) -ge
                        $world.AddSeconds($RouteSeconds) -and $nextScreenshot -gt $RouteSeconds) { break }
                    if ($now -gt $world.AddSeconds($RouteSeconds + 30)) {
                        throw 'Complete frame batches were not emitted through the end of the route.'
                    }
                }
                if ($world -and $nextScreenshot -le $RouteSeconds -and $now -ge $world.AddSeconds($nextScreenshot)) {
                    $relative = $nextScreenshot
                    $image = Join-Path $screenshots ('story-{0:D3}s.jpg' -f $relative)
                    try { $captured = Save-GameScreenshot $fixtureExe $image }
                    catch { $captured = $false; Write-Warning "Could not capture the game window. $_" }
                    if ($captured) {
                        $nextScreenshot += 30
                    } elseif ($now -ge $world.AddSeconds($relative + 5)) {
                        $missedScreenshots.Add($relative)
                        $nextScreenshot += 30
                        Write-Warning "The fixture window was unavailable for screenshot at $relative seconds."
                    }
                }
                if (($now - $lastProgress).TotalSeconds -ge 60) {
                    Write-Host ("Still recording run {0}. Elapsed {1:F0} seconds." -f $run, ($now - $start).TotalSeconds)
                    $lastProgress = $now
                }
                Start-Sleep -Seconds 1
            }
            if ($wrapper.HasExited) { throw 'The fixture quit before the end of the route.' }
        } finally {
            [void][LarpGameplayWindow]::SetThreadExecutionState([uint32]2147483648)
            Stop-FixtureGame $fixtureExe
            if (-not $wrapper.HasExited -and -not $wrapper.WaitForExit(20000)) { $wrapper.Kill() }
            foreach ($file in @($log, "$log.err")) {
                if (Test-Path -LiteralPath $file -PathType Leaf) { Copy-Item -LiteralPath $file -Destination $result }
            }
        }
        $text = Get-RunLog $log
        if ($text -notmatch 'input script: played on pad slot 0' -or $text -notmatch 'the title has its input') {
            throw 'The log did not confirm scripted input and input unlock.'
        }
        if ($text -notmatch ('SHA-256\s+' + $buildHash) -or $text -notmatch 'LARP_FRAME_GENERATION=off' -or
            $text -notmatch 'LARP_HDR=0' -or $text -notmatch 'LARP_DISPLAY_MODE=windowed') {
            throw 'The log did not confirm the fixture executable and the FG-off, windowed SDR overrides.'
        }
        $frames = @(Get-FrameRows $text $world)
        $frames | Export-Csv (Join-Path $result 'frame-times.csv') -NoTypeInformation -Encoding UTF8
        $bounds = $frames | Measure-Object seconds_from_dlss -Minimum -Maximum
        if ($bounds.Minimum -gt $SettleSeconds -or $bounds.Maximum -lt $RouteSeconds) {
            throw 'Frame samples do not span the full gameplay window.'
        }
        $gameplay = @($frames.Where({ $_.seconds_from_dlss -ge $SettleSeconds -and $_.seconds_from_dlss -lt $RouteSeconds }))
        $entry = $frames.Where({ $_.seconds_from_dlss -ge 0 -and $_.seconds_from_dlss -lt $SettleSeconds }) |
            Measure-Object interval_us -Maximum
        $metrics = Get-FrameMetrics $gameplay.interval_us
        $diagnostics = [regex]::Matches($text, '(?m)^\S+\s+(?<level>WARN|ERROR)\s+(?<message>[^\r\n]+)')
        $warnings = @($diagnostics | Where-Object { $_.Groups['level'].Value -eq 'WARN' } |
            Group-Object { Get-WarningKey $_.Groups['message'].Value } |
            ForEach-Object { @{ count = $_.Count; message = $_.Name; first = $_.Group[0].Value } })
        $errors = @($diagnostics | Where-Object { $_.Groups['level'].Value -eq 'ERROR' } |
            ForEach-Object Value)
        $hardware = @($text -split '\r?\n' | Where-Object { $_ -match '^(larp\s+build|cpu\s+|gpu\s+|launch\s+)' })
        $manifest = @($text -split '\r?\n' | Where-Object { $_ -match 'pipeline warm manifest:' })
        $met = $metrics.typical_target_met -and $metrics.one_percent_target_met -and $metrics.tenth_percent_target_met
        [ordered]@{
            completed = $true
            targets_met = $met
            executable_sha256 = $buildHash
            route_sha256 = $routeHash
            run = $run
            dlss_utc = $world.ToString('o')
            output_mode = 'SDR'
            display_mode = 'windowed'
            measured_from_seconds = $SettleSeconds
            measured_until_seconds = $RouteSeconds
            world_entry_max_ms = $entry.Maximum / 1000.0
            runtime_identity = $hardware
            warm_manifest = $manifest
            metrics = $metrics
            warnings = $warnings
            errors = $errors
            screenshot_directory = $screenshots
            missing_screenshots_seconds = $missedScreenshots.ToArray()
            screenshot_review = 'pending'
        } | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath (Join-Path $result 'result.json') -Encoding UTF8
        Write-Host ("Run {0}: typical {1} FPS, 1% low {2}, 0.1% low {3}, targets met: {4}. {5}" -f
            $run, $metrics.typical_fps, $metrics.fps_1_percent_low, $metrics.fps_0_1_percent_low, $met, $result)
        $allPassed = $allPassed -and $met -and ($errors.Count -eq 0) -and ($missedScreenshots.Count -eq 0)
    } catch {
        $allPassed = $false
        [ordered]@{ completed = $false; executable_sha256 = $buildHash; error = $_.Exception.Message } |
            ConvertTo-Json | Set-Content -LiteralPath (Join-Path $result 'result.json') -Encoding UTF8
        Write-Warning "Run $run could not be validated. $_ ($result)"
    }
}
if (-not $allPassed) { exit 1 }
