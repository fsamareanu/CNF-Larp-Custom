#Requires -Version 5.1
[CmdletBinding(DefaultParameterSetName = 'Play')]
param(
    [Parameter(Mandatory, ParameterSetName = 'Play')][string]$WorkspaceRoot,
    [Parameter(Mandatory, ParameterSetName = 'Play')][string]$InstallRoot,
    [Parameter(Mandatory, ParameterSetName = 'Play')][string]$Executable,
    [Parameter(Mandatory, ParameterSetName = 'Play')][string]$InputScript,
    [Parameter(ParameterSetName = 'Play')][string]$ShaderPack,
    [Parameter(ParameterSetName = 'Play')][string]$Fixture,
    [Parameter(ParameterSetName = 'Play')][ValidatePattern('^[A-Za-z0-9_-]+\.exe$')][string]$FixtureExecutableName = 'larp.exe',
    [Parameter(ParameterSetName = 'Play')][ValidatePattern('^\d{8}T\d{9}Z$')][string]$ResumeBatch,
    [Parameter(ParameterSetName = 'Play')][switch]$StopOnReproducedStutter,
    [Parameter(ParameterSetName = 'Play')][switch]$ImprovementTest,
    [Parameter(ParameterSetName = 'Play')][ValidateRange(1, 5)][int]$Runs = 2,
    [Parameter(Mandatory, ParameterSetName = 'Validate')][switch]$ValidateOnly
)

$ErrorActionPreference = 'Stop'
$Invariant = [Globalization.CultureInfo]::InvariantCulture
$FramePattern = '(?m)^(?<utc>\d{4}-\d\d-\d\dT[\d:.]+Z)[^\r\n]*?base frame intervals us: (?<times>\d+(?:,\d+)+)'
$WorldPattern = '(?m)^(?<utc>\d{4}-\d\d-\d\dT[\d:.]+Z)[^\r\n]*?DLSS: feature made(?: render=(?<render>\d+x\d+) output=(?<output>\d+x\d+))?'
$Floor = 700GB
$RouteSeconds = 300
$SettleSeconds = 5
$StutterStartSeconds = 3
$StutterCheckpointSeconds = 140

if ($ImprovementTest -and $StopOnReproducedStutter) {
    throw 'Choose either the fixed short improvement test or the extendable reproduction test.'
}
if ($ResumeBatch -and (!$Fixture -or $ShaderPack)) {
    throw 'Resuming requires the original fixture and uses its staged shader pack.'
}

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
        frames_at_least_40_ms = @($Intervals.Where({ $_ -ge 40000 })).Count
        frames_over_40_ms = @($Intervals.Where({ $_ -gt 40000 })).Count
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

function Test-WarmManifestLoaded([string]$Text) {
    $Text -match '(?m)^\S+\s+INFO\s+larp_gpu::pipeline::manifest: pipeline warm manifest: loaded,'
}

function Get-BenchmarkLaunchMismatches([string]$Text) {
    $launch = [regex]::Match($Text, '(?m)^launch\s+[^\r\n]+').Value
    foreach ($expected in @('LARP_FRAME_RATE=60', 'LARP_UPSCALER=dlss', 'LARP_UPSCALER_SCALE=performance',
            'LARP_FRAME_GENERATION=off', 'LARP_DLSS_NR=0', 'LARP_HDR=0', 'LARP_DISPLAY_MODE=windowed')) {
        if ($launch -notmatch ('(?<!\S)' + [regex]::Escape($expected) + '(?!\S)')) {
            $expected
        }
    }
}

function Get-BenchmarkRuntimeMismatches([string]$Text) {
    if ($Text -match '(?m)^(?:\S+\s+INFO\s+larp::safe_mode:\s+)?SAFE MODE: crash-recovery overrides') {
        'crash-recovery Safe Mode was active'
    }
    foreach ($feature in [regex]::Matches($Text, $WorldPattern)) {
        $render = $feature.Groups['render'].Value
        $output = $feature.Groups['output'].Value
        if ($render -ne '1920x1088' -or $output -ne '3840x2160') {
            if (!$render -or !$output) { 'the DLSS render and output sizes were not logged' }
            else { "DLSS used $render -> $output instead of 1920x1088 -> 3840x2160" }
        }
    }
}

function Set-BenchmarkExecutableTarget([string]$Launcher, [string]$ExecutableName) {
    if ($ExecutableName -ieq 'larp.exe') { return $Launcher }
    $target = 'Join-Path $bin ''larp.exe'''
    if ([regex]::Matches($Launcher, [regex]::Escape($target)).Count -ne 1) {
        throw 'The fixture launcher needs a single LARP executable target.'
    }
    # The executable name is validated by the Play parameter and contains no path or quoting.
    $Launcher.Replace($target, ('Join-Path $bin ''{0}''' -f $ExecutableName))
}

function Test-ReproducedStutter([object[]]$Frames) {
    $slow = @($Frames.Where({ $_.seconds_from_dlss -ge $StutterStartSeconds -and
        $_.seconds_from_dlss -lt $StutterCheckpointSeconds -and $_.interval_us -ge 40000 }))
    $slow.Count -ge 3 -or $slow.Where({ $_.interval_us -ge 80000 }, 'First').Count -gt 0
}

function Get-BenchmarkGpuFault([string]$Text) {
    $pattern = '(?im)^\S+\s+ERROR\b[^\r\n]*(?:host GPU device removed|DXGI_ERROR_DEVICE_(?:REMOVED|HUNG|RESET)|\b0x887A000[567]\b)[^\r\n]*'
    $fault = [regex]::Match($Text, $pattern)
    if ($fault.Success) { $fault.Value }
}

if ($ValidateOnly) {
    $fault = '2026-01-01T00:00:01Z ERROR larp_gpu::host: device stopped (0x887A0006)'
    if ((Get-BenchmarkGpuFault $fault) -cne $fault -or
        (Get-BenchmarkGpuFault ($fault.Replace('ERROR', 'INFO')))) {
        throw 'GPU fault detection did not distinguish a device error from an informational message.'
    }
    $steady = [long[]](@(18000) * 2000)
    $good = Get-FrameMetrics $steady
    if (-not ($good.typical_target_met -and $good.one_percent_target_met -and $good.tenth_percent_target_met)) {
        throw 'Steady synthetic frames should pass.'
    }
    $steady[0] = 200000
    $bad = Get-FrameMetrics $steady
    if ($bad.one_percent_target_met -or $bad.tenth_percent_target_met -or
        $bad.longest_ms -ne 200 -or $bad.frames_at_least_40_ms -ne 1) {
        throw 'The synthetic hitch was not scored correctly.'
    }
    $steady[0] = 40000
    $steady[1] = 39999
    $steady[2] = 40001
    $boundary = Get-FrameMetrics $steady
    if ($boundary.frames_at_least_40_ms -ne 2 -or $boundary.frames_over_40_ms -ne 1) {
        throw 'The spike counters did not distinguish the 40 ms boundary.'
    }
    $launch = 'launch    LARP_FRAME_RATE=60 LARP_UPSCALER=dlss LARP_UPSCALER_SCALE=performance LARP_FRAME_GENERATION=off LARP_DLSS_NR=0 LARP_HDR=0 LARP_DISPLAY_MODE=windowed'
    if (@(Get-BenchmarkLaunchMismatches $launch).Count -ne 0 -or
        @(Get-BenchmarkLaunchMismatches ($launch.Replace('RATE=60', 'RATE=600')))[0] -ne 'LARP_FRAME_RATE=60' -or
        @(Get-BenchmarkLaunchMismatches ($launch.Replace('SCALE=performance', 'SCALE=0.40')))[0] -ne 'LARP_UPSCALER_SCALE=performance') {
        throw 'The recorded benchmark profile was not checked correctly.'
    }
    $feature = '2026-01-01T00:00:02Z INFO larp_gpu::dlss: DLSS: feature made'
    $normalRuntime = "$feature render=1920x1088 output=3840x2160 perf_quality=0 preset=`"M`""
    $recoveryRuntime = '2026-01-01T00:00:01Z INFO larp::safe_mode: SAFE MODE: crash-recovery overrides for this run only'
    if (@(Get-BenchmarkRuntimeMismatches $normalRuntime).Count -ne 0 -or
        @(Get-BenchmarkRuntimeMismatches $recoveryRuntime).Count -ne 1 -or
        @(Get-BenchmarkRuntimeMismatches $feature).Count -ne 1 -or
        @(Get-BenchmarkRuntimeMismatches ($normalRuntime + "`n$feature render=960x544 output=1920x1080")).Count -ne 1) {
        throw 'Runtime validation did not distinguish the normal rendering profile from recovery or a resize.'
    }
    $oldTarget = 'Start-Process -FilePath (Join-Path $bin ''larp.exe'') -NoNewWindow'
    $newTarget = 'Start-Process -FilePath (Join-Path $bin ''benchmark.exe'') -NoNewWindow'
    if ((Set-BenchmarkExecutableTarget $oldTarget 'benchmark.exe') -cne $newTarget -or
        (Set-BenchmarkExecutableTarget $oldTarget 'larp.exe') -cne $oldTarget) {
        throw 'The benchmark executable alias did not preserve the launcher arguments.'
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
    $manifest = '2026-01-01T00:00:02Z INFO larp_gpu::pipeline::manifest: pipeline warm manifest:'
    if (!(Test-WarmManifestLoaded "$manifest loaded, pipelines with a blob on disk are passed over undescribed entries=42") -or
        (Test-WarmManifestLoaded "$manifest made under another build, not used, written anew")) {
        throw 'Manifest reuse was not distinguished from a rebuild.'
    }
    $entrySpikes = @([pscustomobject]@{ seconds_from_dlss = 2.9; interval_us = 1500000 })
    $gameplaySpikes = @([pscustomobject]@{ seconds_from_dlss = 3.1; interval_us = 80000 })
    if ((Test-ReproducedStutter $entrySpikes) -or !(Test-ReproducedStutter $gameplaySpikes)) {
        throw 'Early stop confused the entry hitch with a gameplay stutter.'
    }
    Write-Host 'Gameplay frame scoring, batch parsing and manifest checks passed.'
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
    Get-Process -Name ([IO.Path]::GetFileNameWithoutExtension($FixtureExe)) -ErrorAction SilentlyContinue |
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
$gameProcessNames = @('larp', [IO.Path]::GetFileNameWithoutExtension($FixtureExecutableName))
if (Get-Process -Name $gameProcessNames -ErrorAction SilentlyContinue) { throw 'Close existing LARP sessions before benchmarking.' }

$route = (Resolve-Path -LiteralPath $InputScript).ProviderPath
if (!(Test-Path -LiteralPath $route -PathType Leaf)) { throw 'The benchmark input script must be a file.' }
$buildHash = (Get-FileHash -LiteralPath $binary -Algorithm SHA256).Hash
$routeHash = (Get-FileHash -LiteralPath $route -Algorithm SHA256).Hash
$installLauncher = Join-Path $install 'bin\launch.ps1'
$batchId = if ($ResumeBatch) { $ResumeBatch } else { [DateTime]::UtcNow.ToString('yyyyMMddTHHmmssfffZ') }
$batch = Join-Path $fixturePath "batch-$batchId"
$gameRoot = Join-Path $batch 'game'
$seed = Join-Path $batch 'starting-state'
$seedLauncher = Join-Path $seed 'launch.ps1'
$startingLauncher = [IO.File]::ReadAllText($(if ($ResumeBatch) { $seedLauncher } else { $installLauncher }))
$template = Set-BenchmarkExecutableTarget $startingLauncher $FixtureExecutableName
$anchor = '(?m)^\$logs = Join-Path \$here ''logs''\r?$'
if ([regex]::Matches($template, $anchor).Count -ne 1) {
    throw 'The fixture launcher needs the CNF layout with a single logs path declaration.'
}
$overrides = @'
# Automated gameplay fixture. The installed launcher and user settings remain outside this tree.
$env:LARP_INPUT_SCRIPT = Join-Path $here 'benchmark.input'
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
$launcherPaths = @'
$env:LARP_CACHE_DIR = '__CACHE__'
$fixtureState = '__STATE__'
$env:LARP_DATA_DIR = Join-Path $fixtureState 'data'
$logs = Join-Path $fixtureState 'logs'
'@
$template = [regex]::Replace($template, $anchor, [Text.RegularExpressions.MatchEvaluator]{
    param($match)
    $overrides + [Environment]::NewLine + $launcherPaths
})
$scriptErrors = $null
$tokens = $null
$null = [Management.Automation.Language.Parser]::ParseInput($template, [ref]$tokens, [ref]$scriptErrors)
if ($scriptErrors.Count) { throw "Fixture launcher syntax failed: $scriptErrors" }

# Replacement shader and Agility DLL paths contribute to the warm manifest identity.
# Stage one runtime per batch and give each run a fresh copy of the same saved state.
$fixtureExe = Join-Path (Join-Path $gameRoot 'bin') $FixtureExecutableName
$launcher = Join-Path $gameRoot 'bin\launch.ps1'
$fixtureRoute = Join-Path $gameRoot 'benchmark.input'
if ($ResumeBatch) {
    foreach ($path in @($batch, $gameRoot, (Join-Path $gameRoot 'bin'), $seed, (Join-Path $seed 'data'))) {
        $directory = Get-Item -LiteralPath $path
        if (!$directory.PSIsContainer -or ($directory.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            throw "Cannot resume with an invalid fixture directory: $path"
        }
    }
    if ((Get-FileHash -LiteralPath $fixtureRoute).Hash -ne $routeHash) { throw 'The resumed fixture input script has changed.' }
} else {
    New-Item -ItemType Directory -Path $gameRoot, $seed | Out-Null
    Copy-FixtureTree (Join-Path $install 'bin') (Join-Path $gameRoot 'bin') -OmitShaderPack
    Copy-FixtureTree (Join-Path $install 'data') (Join-Path $seed 'data')
    $pack = if ($ShaderPack) { $ShaderPack } else { Join-Path $install 'bin\shader-replace' }
    if (Test-Path -LiteralPath $pack -PathType Container) {
        Copy-FixtureTree $pack (Join-Path $gameRoot 'bin\shader-replace')
    }
    Copy-Item -LiteralPath (Join-Path $install 'game-dir.txt'), (Join-Path $install 'options.ini') -Destination $seed
    [IO.File]::WriteAllText($seedLauncher, $startingLauncher)
    Copy-Item -LiteralPath $binary -Destination $fixtureExe -Force
    Copy-Item -LiteralPath $route -Destination $fixtureRoute
}

$allPassed = $true
for ($run = 1; $run -le $Runs; $run++) {
    Assert-FreeSpace $traceRoot 2GB
    $stamp = [DateTime]::UtcNow.ToString('yyyyMMddTHHmmssfffZ')
    $result = Join-Path $traceRoot "$stamp-story-$run"
    $runState = Join-Path $batch "state-$stamp"
    $screenshots = Join-Path $workspace "build\screenshots\$stamp-story-$run"
    New-Item -ItemType Directory -Path $result, $runState, $screenshots -Force | Out-Null
    $gpuFault = $null
    $log = Join-Path $runState 'logs\play.log'
    try {
        if (Get-Process -Name $gameProcessNames -ErrorAction SilentlyContinue) { throw 'Close existing LARP sessions before benchmarking.' }
        Copy-FixtureTree (Join-Path $seed 'data') (Join-Path $runState 'data')
        Copy-Item -LiteralPath (Join-Path $seed 'game-dir.txt'), (Join-Path $seed 'options.ini') -Destination $gameRoot -Force
        if ((Get-FileHash -LiteralPath $fixtureExe).Hash -ne $buildHash) { throw 'Fixture executable checksum mismatch.' }
        $template.Replace('__CACHE__', $fixtureCache.Replace("'", "''")).Replace('__STATE__', $runState.Replace("'", "''")) |
            Set-Content -LiteralPath $launcher -Encoding UTF8
        $start = [DateTimeOffset]::UtcNow
        Write-Host "Run $run/$Runs. Watching $log."
        $windowsPowerShell = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
        $wrapper = Start-Process -FilePath $windowsPowerShell -ArgumentList (
            '-NoProfile -ExecutionPolicy Bypass -File "{0}"' -f $launcher
        ) -WorkingDirectory $gameRoot -NoNewWindow -PassThru -RedirectStandardOutput (Join-Path $result 'launcher.stdout.log') `
            -RedirectStandardError (Join-Path $result 'launcher.stderr.log')
        $world = $null
        $lastProgress = $start
        $seenDiagnostics = 0
        $seenWarningKeys = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
        $nextScreenshot = 0
        $nextWarmupScreenshot = $start
        $inputUnlocked = $false
        $warmManifestLoaded = $false
        $runSeconds = if ($ImprovementTest) { $StutterCheckpointSeconds } else { $RouteSeconds }
        $checkpointChecked = !$StopOnReproducedStutter
        $missedScreenshots = [Collections.Generic.List[int]]::new()
        # Keep the machine awake while allowing its displays to follow Windows power policy.
        [void][LarpGameplayWindow]::SetThreadExecutionState([uint32]2147483649)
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
                    $gpuFault = Get-BenchmarkGpuFault $line
                    if ($gpuFault) { throw 'GPU device fault detected. Stopping the batch before another run.' }
                }
                $seenDiagnostics = $diagnostics.Count
                if (!$world) {
                    $runtimeMismatches = @(Get-BenchmarkRuntimeMismatches $text)
                    if ($runtimeMismatches.Count) {
                        throw ('The benchmark fixture left its required runtime profile: ' + ($runtimeMismatches -join ', '))
                    }
                }
                if (!$warmManifestLoaded -and (Test-WarmManifestLoaded $text)) {
                    $warmManifestLoaded = $true
                    Write-Host 'The pipeline warm manifest loaded.'
                }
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
                        Write-Host 'DLSS initialized. Measuring the unattended story.'
                    } elseif (($now - $start).TotalMinutes -ge 15) {
                        throw 'The fixture did not reach the DLSS gameplay checkpoint within 15 minutes.'
                    }
                }
                if ($world -and !$checkpointChecked -and $now -ge $world.AddSeconds($StutterCheckpointSeconds)) {
                    $lastBatch = [regex]::Match($text, $FramePattern, [Text.RegularExpressions.RegexOptions]::RightToLeft)
                    if ($lastBatch.Success -and [DateTimeOffset]::Parse($lastBatch.Groups['utc'].Value, $Invariant) -ge
                        $world.AddSeconds($StutterCheckpointSeconds)) {
                        $checkpointChecked = $true
                        if (Test-ReproducedStutter @(Get-FrameRows $text $world)) {
                            $runSeconds = $StutterCheckpointSeconds
                            Write-Host "Post-entry stutter reproduced by $StutterCheckpointSeconds seconds."
                        } else {
                            Write-Host "No qualifying post-entry stutter by $StutterCheckpointSeconds seconds. Continuing to five minutes."
                        }
                    }
                }
                if ($world -and $now -ge $world.AddSeconds($runSeconds)) {
                    $lastBatch = [regex]::Match($text, $FramePattern, [Text.RegularExpressions.RegexOptions]::RightToLeft)
                    if ($lastBatch.Success -and [DateTimeOffset]::Parse($lastBatch.Groups['utc'].Value, $Invariant) -ge
                        $world.AddSeconds($runSeconds) -and $nextScreenshot -gt $runSeconds) { break }
                    if ($now -gt $world.AddSeconds($runSeconds + 30)) {
                        throw 'Complete frame batches were not emitted through the end of the route.'
                    }
                }
                if ($world -and $nextScreenshot -le $runSeconds -and $now -ge $world.AddSeconds($nextScreenshot)) {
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
        $gpuFault = Get-BenchmarkGpuFault $text
        if ($gpuFault) { throw 'GPU device fault detected. Stopping the batch before another run.' }
        if ($text -notmatch 'input script: played on pad slot 0' -or $text -notmatch 'the title has its input') {
            throw 'The log did not confirm scripted input and input unlock.'
        }
        if ($text -notmatch ('SHA-256\s+' + $buildHash)) {
            throw 'The log did not confirm the fixture executable hash.'
        }
        $profileMismatches = @(Get-BenchmarkLaunchMismatches $text) + @(Get-BenchmarkRuntimeMismatches $text)
        if ($profileMismatches.Count) {
            throw ('The launch log did not confirm: ' + ($profileMismatches -join ', '))
        }
        $frames = @(Get-FrameRows $text $world)
        $frames | Export-Csv (Join-Path $result 'frame-times.csv') -NoTypeInformation -Encoding UTF8
        $bounds = $frames | Measure-Object seconds_from_dlss -Minimum -Maximum
        $scoreStart = if ($ImprovementTest -or $StopOnReproducedStutter) { $StutterStartSeconds } else { $SettleSeconds }
        if ($bounds.Minimum -gt $scoreStart -or $bounds.Maximum -lt $runSeconds) {
            throw 'Frame samples do not span the full gameplay window.'
        }
        $gameplay = @($frames.Where({ $_.seconds_from_dlss -ge $scoreStart -and $_.seconds_from_dlss -lt $runSeconds }))
        $entry = $frames.Where({ $_.seconds_from_dlss -ge 0 -and $_.seconds_from_dlss -lt $scoreStart }) |
            Measure-Object interval_us -Maximum
        $metrics = Get-FrameMetrics $gameplay.interval_us
        $diagnostics = [regex]::Matches($text, '(?m)^\S+\s+(?<level>WARN|ERROR)\s+(?<message>[^\r\n]+)')
        $warnings = @($diagnostics | Where-Object { $_.Groups['level'].Value -eq 'WARN' } |
            Group-Object { Get-WarningKey $_.Groups['message'].Value } |
            ForEach-Object { @{ count = $_.Count; message = $_.Name; first = $_.Group[0].Value } })
        $errors = @($diagnostics | Where-Object { $_.Groups['level'].Value -eq 'ERROR' } |
            ForEach-Object Value)
        $hardware = @($text -split '\r?\n' | Where-Object { $_ -match '^(larp\s+build|cpu\s+|gpu\s+|launch\s+)' })
        $dlssFeatures = @($text -split '\r?\n' | Where-Object { $_ -match 'DLSS: feature made' })
        $manifest = @($text -split '\r?\n' | Where-Object { $_ -match 'pipeline warm manifest:' })
        $fullBenchmark = !$StopOnReproducedStutter -and !$ImprovementTest
        $met = $metrics.typical_target_met -and $metrics.one_percent_target_met -and $metrics.tenth_percent_target_met
        [ordered]@{
            completed = $true
            full_benchmark = $fullBenchmark
            targets_met = if ($fullBenchmark) { $met } else { $null }
            executable_sha256 = $buildHash
            fixture_executable_name = $FixtureExecutableName
            route_sha256 = $routeHash
            batch = $batchId
            run = $run
            dlss_utc = $world.ToString('o')
            output_mode = 'SDR'
            display_mode = 'windowed'
            measured_from_seconds = $scoreStart
            measured_until_seconds = $runSeconds
            stopped_after_reproduced_stutter = $StopOnReproducedStutter -and $runSeconds -eq $StutterCheckpointSeconds
            improvement_test = $ImprovementTest.IsPresent
            world_entry_max_ms = $entry.Maximum / 1000.0
            runtime_identity = $hardware
            dlss_features = $dlssFeatures
            warm_manifest = $manifest
            warm_manifest_loaded = Test-WarmManifestLoaded $text
            metrics = $metrics
            warnings = $warnings
            errors = $errors
            screenshot_directory = $screenshots
            missing_screenshots_seconds = $missedScreenshots.ToArray()
            screenshot_review = 'pending'
        } | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath (Join-Path $result 'result.json') -Encoding UTF8
        $assessment = if ($fullBenchmark) { "targets met: $met" } else { 'short comparison' }
        Write-Host ("Run {0}: typical {1} FPS, 1% low {2}, 0.1% low {3}, {4}. {5}" -f
            $run, $metrics.typical_fps, $metrics.fps_1_percent_low, $metrics.fps_0_1_percent_low, $assessment, $result)
        $allPassed = $allPassed -and (!$fullBenchmark -or $met) -and ($errors.Count -eq 0) -and ($missedScreenshots.Count -eq 0)
    } catch {
        $allPassed = $false
        if (!$gpuFault) { $gpuFault = Get-BenchmarkGpuFault (Get-RunLog $log) }
        [ordered]@{ completed = $false; executable_sha256 = $buildHash; error = $_.Exception.Message; gpu_fault = $gpuFault } |
            ConvertTo-Json | Set-Content -LiteralPath (Join-Path $result 'result.json') -Encoding UTF8
        Write-Warning "Run $run could not be validated. $_ ($result)"
        if ($gpuFault) {
            Write-Warning $gpuFault
            break
        }
    }
}
if (-not $allPassed) { exit 1 }
