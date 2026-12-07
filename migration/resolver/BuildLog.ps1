#Requires -Version 5.1
param([string]$WorkerRequest)

function Enter-LarpBuildStage {
    param([string]$Name)
    Write-Host "[LARP stage] $Name"
}

function Invoke-LarpLoggedCommand {
    param([string]$Program, [string[]]$Arguments, [switch]$CaptureOutput)
    $task = "$Program $($Arguments -join ' ')"
    $timer = [Diagnostics.Stopwatch]::StartNew()
    $code = 1
    Write-Host "[task begin] $task"
    try {
        if ($CaptureOutput) {
            & $Program @Arguments | ForEach-Object {
                Write-Host "[LARP captured stdout] $_"
                $_
            }
        } else {
            & $Program @Arguments
        }
        $code = $LASTEXITCODE
    } finally {
        Write-Host "[task end] $task | duration=$($timer.Elapsed) | exit=$code"
        $global:LASTEXITCODE = $code
    }
}

function Open-LarpLogWriter {
    param([string]$Path)
    $writer = [IO.StreamWriter]::new($Path, $true, [Text.UTF8Encoding]::new($false))
    $writer.AutoFlush = $true
    return $writer
}

function Write-LarpLogRecord {
    param($Log, [string]$Stream, [AllowEmptyString()][string]$Message)
    $record = '{0:o} [{1}] [{2}] {3}' -f [DateTimeOffset]::Now, $Log.Stage, $Stream, $Message
    foreach ($writer in @($Log.Latest, $Log.Detail, $Log.Archive)) {
        if ($null -ne $writer) { $writer.WriteLine($record) }
    }
}

function Open-LarpLogDestination {
    param($Log, [string]$SourceRoot)
    # The generated logs must not appear as local source changes.
    $excludePath = Join-Path $SourceRoot '.git\info\exclude'
    $rules = @('/logs/latest-build.log', '/logs/runs/*.log', '/logs/runs/*-build-summary.txt', '/logs/attempts/*.log')
    $currentRules = if ([IO.File]::Exists($excludePath)) { [IO.File]::ReadAllLines($excludePath) } else { @() }
    $missing = @($rules | Where-Object { $_ -cnotin $currentRules })
    if ($missing.Count) {
        [void][IO.Directory]::CreateDirectory((Split-Path -Parent $excludePath))
        [IO.File]::AppendAllText($excludePath, "`n" + ($missing -join "`n") + "`n")
    }

    $Log.Root = Join-Path $SourceRoot 'logs'
    [void][IO.Directory]::CreateDirectory((Join-Path $Log.Root 'runs'))
    [void][IO.Directory]::CreateDirectory((Join-Path $Log.Root 'attempts'))
    $Log.DetailPath = Join-Path $Log.Root "runs\$($Log.Run).log"
    $Log.Latest = Open-LarpLogWriter (Join-Path $Log.Root 'latest-build.log')
    $Log.Detail = Open-LarpLogWriter $Log.DetailPath
    if ($Log.Bootstrap) {
        $Log.Bootstrap.Dispose()
        $Log.Bootstrap = $null
        foreach ($record in [IO.File]::ReadLines($Log.BootstrapPath)) {
            $Log.Latest.WriteLine($record)
            $Log.Detail.WriteLine($record)
        }
    }
    Write-Host "Live build log: $(Join-Path $Log.Root 'latest-build.log')"
}

function Set-LarpLogAttempt {
    param($Log, [string]$AttemptId)
    if ($Log.Archive -or -not $Log.Root -or $AttemptId -cnotmatch '^\d{8}-\d{6}-\d{3}$') { return }
    $archivePath = Join-Path $Log.Root "attempts\$AttemptId.log"
    $Log.Archive = Open-LarpLogWriter $archivePath
    $stream = [IO.File]::Open($Log.DetailPath, 'Open', 'Read', 'ReadWrite')
    $reader = [IO.StreamReader]::new($stream)
    try {
        while ($null -ne ($record = $reader.ReadLine())) { $Log.Archive.WriteLine($record) }
    } finally { $reader.Dispose() }
    Write-Host "Build attempt log: $archivePath"
}

function Invoke-LarpBuildLogging {
    param([string]$ScriptPath, [System.Collections.IDictionary]$Parameters, [string]$SourceRoot, [switch]$Resume)
    $workerPath = $MyInvocation.MyCommand.ScriptBlock.File
    . (Join-Path (Split-Path -Parent $workerPath) 'BuildSummary.ps1')
    $started = [DateTime]::UtcNow
    if ([string]::IsNullOrWhiteSpace($SourceRoot)) { $SourceRoot = 'D:\work\larp-updater-source-custom\build' }
    $source = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($SourceRoot)
    $gitDir = Join-Path $source '.git'
    $utf8 = [Text.UTF8Encoding]::new($false)
    $run = [DateTime]::UtcNow.ToString('yyyyMMdd-HHmmss-fff') + "-$PID"
    $log = @{
        Run = $run; Root = $null; Stage = 'Workflow startup'
        Latest = $null; Detail = $null; Archive = $null
        DetailPath = $null; Bootstrap = $null; BootstrapPath = $null
    }
    $hasher = [Security.Cryptography.SHA256]::Create()
    try { $lockKey = [Convert]::ToBase64String($hasher.ComputeHash($utf8.GetBytes($source.ToUpperInvariant()))).Replace('/', '_') }
    finally { $hasher.Dispose() }
    $lockPath = Join-Path ([IO.Path]::GetTempPath()) "larp-logging-$lockKey.lock"
    try {
        $lock = [IO.FileStream]::new($lockPath, 'OpenOrCreate', 'ReadWrite', 'None', 4096, 'DeleteOnClose')
    } catch {
        $reason = "Cannot acquire the build log lock for $source : $($_.Exception.Message)"
        $runs = Join-Path $source 'logs\runs'
        if (-not [IO.Directory]::Exists($runs)) { $runs = [IO.Path]::GetTempPath() }
        $failureLog = Join-Path $runs "$run.log"
        [IO.File]::WriteAllText($failureLog, "$($started.ToString('o')) [Workflow startup] [stderr] $reason", $utf8)
        Write-LarpRunSummary -Path (Join-Path $runs "$run-build-summary.txt") -Detail $failureLog -Run $run -Started $started `
            -Elapsed ([DateTime]::UtcNow - $started) -ExitCode 1 -Stage 'Workflow startup' -Script (Split-Path -Leaf $ScriptPath)
        throw $reason
    }

    $process = $null
    $attemptId = $snapshotSummary = ''
    $summaryContext = [Collections.Generic.List[string]]::new()
    $timer = [Diagnostics.Stopwatch]::StartNew()
    $stageTimer = [Diagnostics.Stopwatch]::StartNew()
    $exitCode = 1
    try {
        if ([IO.Directory]::Exists($gitDir)) {
            Open-LarpLogDestination $log $source
            if ($Resume) {
                # The updater verifies the manifest and its refs separately.
                $savedPath = Join-Path $gitDir 'larp-build-attempt.json'
                if ([IO.File]::Exists($savedPath)) {
                    try { $saved = Get-Content -LiteralPath $savedPath -Raw | ConvertFrom-Json -ErrorAction Stop }
                    catch { $saved = $null }
                    if ($saved) { $attemptId = $saved.id; Set-LarpLogAttempt $log $attemptId }
                }
            }
        } else {
            # Git clone requires an empty destination. Promote this log when the checkout exists.
            $log.BootstrapPath = Join-Path ([IO.Path]::GetTempPath()) "larp-build-$run.log"
            $log.Bootstrap = Open-LarpLogWriter $log.BootstrapPath
            $log.Detail = $log.Bootstrap
            Write-Host "Build log until source checkout exists: $($log.BootstrapPath)"
        }
        Write-LarpLogRecord $log 'stage begin' $log.Stage
        $options = @('Latest', 'Resume', 'AuditOnly', 'PerformanceDiscoveryOnly', 'PatchOnly', 'BuildOnly', 'RunTests', 'Rollback', 'SkipPrecompile') |
            Where-Object { $Parameters[$_] }
        Write-LarpLogRecord $log 'run begin' "run=$run | script=$(Split-Path -Leaf $ScriptPath) | options=$($options -join ',')"

        # A child console captures host output, Out-Host and both native streams.
        # Pass parameters as data so paths and arguments never become PowerShell code.
        $bound = @{}
        foreach ($key in $Parameters.Keys) {
            $value = $Parameters[$key]
            $bound[$key] = if ($value -is [switch]) { [bool]$value } else { $value }
        }
        $request = @{ Path = $ScriptPath; Parameters = $bound } | ConvertTo-Json -Compress
        $encodedRequest = [Convert]::ToBase64String($utf8.GetBytes($request))
        $hostName = if ($PSVersionTable.PSEdition -eq 'Desktop') { 'powershell.exe' } else { 'pwsh.exe' }
        $start = [Diagnostics.ProcessStartInfo]::new((Join-Path $PSHOME $hostName))
        # Windows PowerShell serializes host messages to stderr with -EncodedCommand.
        $start.Arguments = '-NoProfile -NonInteractive -File "' + $workerPath + '" -WorkerRequest ' + $encodedRequest
        $start.WorkingDirectory = $ExecutionContext.SessionState.Path.CurrentFileSystemLocation.Path
        $start.UseShellExecute = $false
        $start.CreateNoWindow = $true
        $start.RedirectStandardOutput = $true
        $start.RedirectStandardError = $true
        $start.StandardOutputEncoding = $utf8
        $start.StandardErrorEncoding = $utf8
        $start.EnvironmentVariables['LARP_RUN_STARTED_UTC'] = $started.ToString('o')
        $start.EnvironmentVariables['LARP_RUN_LOG'] = Join-Path $source "logs\runs\$run.log"
        $process = [Diagnostics.Process]::Start($start)
        $readers = @{ stdout = $process.StandardOutput; stderr = $process.StandardError }
        $pending = @{ stdout = $readers.stdout.ReadLineAsync(); stderr = $readers.stderr.ReadLineAsync() }
        while ($pending.Count) {
            $streams = @($pending.Keys)
            $tasks = [Threading.Tasks.Task[]]@(foreach ($stream in $streams) { $pending[$stream] })
            $index = [Threading.Tasks.Task]::WaitAny($tasks, 250)
            if ($index -lt 0) { continue }
            $stream = $streams[$index]
            $line = $pending[$stream].GetAwaiter().GetResult()
            if ($null -eq $line) { $pending.Remove($stream); continue }
            $pending[$stream] = $readers[$stream].ReadLineAsync()
            if ($stream -eq 'stdout' -and $line.StartsWith('[LARP captured stdout] ')) {
                Write-LarpLogRecord $log 'stdout' $line.Substring('[LARP captured stdout] '.Length)
                continue
            } elseif ($stream -eq 'stdout' -and $line -match '^\[LARP stage\] (.+)$') {
                $next = $Matches[1]
                if (-not $log.Root -and $next -eq 'Verify source checkout' -and [IO.Directory]::Exists($gitDir)) {
                    Open-LarpLogDestination $log $source
                }
                Write-LarpLogRecord $log 'stage end' "duration=$($stageTimer.Elapsed) | exit=0"
                $log.Stage = $next
                $stageTimer.Restart()
                Write-LarpLogRecord $log 'stage begin' $next
            } else {
                if ($stream -eq 'stdout' -and $line -match '^(?:Pinned build attempt|Resuming locked attempt) (\d{8}-\d{6}-\d{3})\b') {
                    $attemptId = $Matches[1]
                    Set-LarpLogAttempt $log $attemptId
                } elseif ($stream -eq 'stdout' -and $line.StartsWith('[LARP summary context] ')) {
                    $summaryContext.Add($line.Substring('[LARP summary context] '.Length))
                } elseif ($stream -eq 'stdout' -and $line.StartsWith('[LARP snapshot summary] ')) {
                    $snapshotSummary = $line.Substring('[LARP snapshot summary] '.Length)
                }
                Write-LarpLogRecord $log $stream $line
            }
            if ($stream -eq 'stderr') { $Host.UI.WriteErrorLine($line) }
            else { Write-Host $line }
        }
        $process.WaitForExit()
        $exitCode = $process.ExitCode
    } catch {
        Write-LarpLogRecord $log 'stderr' ($_ | Out-String).TrimEnd()
        throw
    } finally {
        try {
            if ($process) {
                if (-not $process.HasExited) {
                    if ($PSVersionTable.PSEdition -eq 'Desktop') { $process.Kill() }
                    else { $process.Kill($true) }
                    $process.WaitForExit()
                }
                $process.Dispose()
            }
            Write-LarpLogRecord $log 'stage end' "duration=$($stageTimer.Elapsed) | exit=$exitCode"
            Write-LarpLogRecord $log 'run end' "run=$run | duration=$($timer.Elapsed) | exit=$exitCode"
            $detail = if ($log.DetailPath) { $log.DetailPath } else { $log.BootstrapPath }
            if ($detail) {
                $summary = Join-Path (Split-Path -Parent $detail) ([IO.Path]::GetFileNameWithoutExtension($detail) + '-build-summary.txt')
                Write-LarpRunSummary -Path $summary -Detail $detail -Run $run -Started $started -Elapsed $timer.Elapsed `
                    -ExitCode $exitCode -Stage $log.Stage -AttemptId $attemptId -Script (Split-Path -Leaf $ScriptPath) `
                    -SnapshotSummary $snapshotSummary -Context $summaryContext.ToArray()
                Write-Host "Run summary: $summary"
            }
        } finally {
            foreach ($writer in @($log.Archive, $log.Detail, $log.Latest)) {
                if ($writer) { $writer.Dispose() }
            }
            $lock.Dispose()
        }
    }
    $global:LASTEXITCODE = $exitCode
    if ($exitCode -ne 0) {
        $detail = if ($log.DetailPath) { $log.DetailPath } else { $log.BootstrapPath }
        throw "LARP build exited with code $exitCode. See $detail."
    }
}

if ($WorkerRequest) {
    $ErrorActionPreference = 'Stop'
    $ProgressPreference = 'SilentlyContinue'
    [Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
    $LarpBuildLogWorker = $true
    try {
        $request = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($WorkerRequest)) | ConvertFrom-Json
        $arguments = @{}
        foreach ($property in $request.Parameters.PSObject.Properties) { $arguments[$property.Name] = $property.Value }
        & $request.Path @arguments
        exit 0
    } catch {
        [Console]::Error.WriteLine(($_ | Out-String).TrimEnd())
        exit 1
    }
}
