#Requires -Version 5.1

function Invoke-LarpValidationCommand {
    param([string]$Program, [string[]]$Arguments, [string]$LogPath)
    $timer = [Diagnostics.Stopwatch]::StartNew()
    $previous = $ErrorActionPreference
    try {
        $ErrorActionPreference = 'Continue'
        Invoke-LarpLoggedCommand $Program $Arguments 2>&1 | ForEach-Object {
            $line = "$_"
            if ($_ -is [Management.Automation.ErrorRecord]) { [Console]::Error.WriteLine($line) }
            else { Write-Host $line }
            $line
        } | Tee-Object -LiteralPath $LogPath | Out-Null
        $code = $LASTEXITCODE
    } finally { $ErrorActionPreference = $previous }
    $warnings = @(Select-String -LiteralPath $LogPath -Pattern '^warning(?:\[[^\]]+\])?:' | ForEach-Object Line)
    [ordered]@{
        program = [IO.Path]::GetFileName($Program); arguments = $Arguments
        duration_seconds = [Math]::Round($timer.Elapsed.TotalSeconds, 3)
        exit_code = $code; warnings = $warnings
        status = if ($code -eq 0) { 'PASSED' } else { 'FAILED' }
    }
}

function Get-LarpTestCounts {
    param([string]$Text)
    $counts = [ordered]@{ passed = 0; failed = 0; ignored = 0 }
    foreach ($match in [regex]::Matches($Text, '(?m)^test result: (?:ok|FAILED)\. (\d+) passed; (\d+) failed; (\d+) ignored;')) {
        $counts.passed += [int]$match.Groups[1].Value
        $counts.failed += [int]$match.Groups[2].Value
        $counts.ignored += [int]$match.Groups[3].Value
    }
    $counts
}

function Invoke-LarpBuildTests {
    param([string]$SourceRoot, [string]$Target, [string]$TargetDir)
    $session = Join-Path $TargetDir ('larp-validation\' + [DateTime]::UtcNow.ToString('yyyyMMdd-HHmmss-fff'))
    New-Item -ItemType Directory -Path $session | Out-Null
    $environment = @{}
    foreach ($entry in Get-ChildItem Env:LARP_*) { $environment[$entry.Name] = $entry.Value }
    $oldPath = $env:Path
    $oldCargoColor = $env:CARGO_TERM_COLOR
    try {
        Get-ChildItem Env:LARP_* | ForEach-Object { Remove-Item "Env:$($_.Name)" }
        $env:LARP_CACHE_DIR = Join-Path $session 'cache'
        $env:LARP_DATA_DIR = Join-Path $session 'data'
        $env:LARP_PIPELINE_CACHE_DIR = Join-Path $session 'pipelines'
        $env:CARGO_TERM_COLOR = 'never'
        Enter-LarpBuildStage 'Run workspace regression tests'
        $workspaceLog = Join-Path $session 'workspace.log'
        $workspace = Invoke-LarpValidationCommand cargo @('test', '--locked', '--workspace', '--target', $Target, '--target-dir', $TargetDir) $workspaceLog
        $text = Get-Content -LiteralPath $workspaceLog -Raw
        $workspace.counts = Get-LarpTestCounts $text
        $workspace.passed_tests = @([regex]::Matches($text, '(?m)^test (\S+) \.\.\. ok\r?$') | ForEach-Object { $_.Groups[1].Value })
        if ($workspace.exit_code -ne 0 -or $workspace.counts.failed -or -not $workspace.counts.passed) {
            throw "Workspace tests failed or returned no test results. See $workspaceLog."
        }

        Enter-LarpBuildStage 'Run supplemental D3D12 and DXC regression tests'
        $gpu = [regex]::Match($text, '(?m)^\s*Running .*\(([^\r\n()]*larp_gpu-[a-f0-9]+\.exe)\)').Groups[1].Value
        $dxil = [regex]::Match($text, '(?m)^\s*Running .*\(([^\r\n()]*page_boundaries-[a-f0-9]+\.exe)\)').Groups[1].Value
        if (-not $gpu -or -not $dxil) { throw "Could not identify test executables from $workspaceLog." }
        $gpu = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($gpu)
        $dxil = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($dxil)
        $dxc = if ($env:DXC) { Get-Command $env:DXC -CommandType Application -ErrorAction SilentlyContinue }
        if (-not $dxc) { $dxc = Get-Command dxc.exe -CommandType Application -ErrorAction SilentlyContinue }
        if (-not $dxc) {
            $kit = Join-Path ${env:ProgramFiles(x86)} 'Windows Kits\10\bin'
            $dxc = Get-ChildItem "$kit\*\x64\dxc.exe" -ErrorAction SilentlyContinue | Sort-Object FullName -Descending | Select-Object -First 1
        }
        if (-not $dxc) { throw 'DXC is required for the supplemental shader disassembly test.' }
        $dxcPath = if ($dxc.Source) { $dxc.Source } else { $dxc.FullName }
        $env:Path = (Split-Path -Parent $dxcPath) + [IO.Path]::PathSeparator + $oldPath
        $env:LARP_CARD_TIMES = '1'
        $gpuTests = @(
            'queue::tests::suspend_returns_once_the_flights_in_the_air_have_landed',
            'pipeline::blobs::hardware_test::native_windows_compute_blob_dispatch',
            'pipeline::samplers::tests::places_are_the_lists',
            'list::wait_tests::wait32_mask_on_guest_queues',
            'cardzones::owner_landed_tests::a_list_its_owner_lands_is_summed_stretch_by_stretch_under_its_names',
            'copyback::readbacks::tests::readback_write_ranges_on_hardware',
            'draw::every_rebound_stride_table_lives_until_the_list_is_released',
            'host::meter_tests::the_card_memory_line_follows_the_frame_line_at_info',
            'indirect::clamp_shader_tests::clamp_shader_executes_bit_exact_on_hardware',
            'residency::tests::set_residency_priority_succeeds_for_all_tiers_on_hardware',
            'shader_cache::page_boundary_shader_cache_replays_dispatch',
            'staging::tests::trimming_a_spare_preserves_the_indices_of_queued_uploads'
        )
        $shaderTests = @('dispatch::shader_page_boundaries_dispatch', 'dxil::same_page_x4_dxil')
        $cases = @(foreach ($name in ($gpuTests + $shaderTests)) {
            [ordered]@{ name = $name; mode = 'default'; exe = $(if ($name -in $shaderTests) { $dxil } else { $gpu }) }
        })
        $cases += [ordered]@{ name = 'list::wait_tests::wait32_mask_on_guest_queues'; mode = 'synchronous'; exe = $gpu }
        $timer = [Diagnostics.Stopwatch]::StartNew()
        $checks = @(foreach ($case in $cases) {
            $env:LARP_ASYNC_SUBMIT = if ($case.mode -eq 'synchronous') { '0' } else { $null }
            $leaf = ($case.name -split '::')[-1] + '-' + $case.mode + '.log'
            $log = Join-Path $session $leaf
            $result = Invoke-LarpValidationCommand $case.exe @($case.name, '--exact', '--ignored', '--nocapture') $log
            $output = Get-Content -LiteralPath $log -Raw
            $result.name = $case.name
            $result.submission_mode = $case.mode
            $result.counts = Get-LarpTestCounts $output
            if ($result.counts.passed -ne 1 -or $result.counts.failed) { $result.status = 'FAILED' }
            if ($result.status -eq 'PASSED' -and $case.name -like '*::places_are_the_lists' -and $output -match 'static samplers are not primed; skipped') {
                $result.status = 'NOT_APPLICABLE'
                $result.reason = 'The test requires NVIDIA on native Windows.'
            }
            $result
        })
        $failures = @($checks | Where-Object status -eq 'FAILED')
        if ($failures.Count) { throw "Supplemental regression failed: $($failures.name -join ', '). Logs: $session" }
        [ordered]@{
            status = 'PASSED'; workspace = $workspace
            supplemental = [ordered]@{
                status = 'PASSED'; duration_seconds = [Math]::Round($timer.Elapsed.TotalSeconds, 3)
                passed = @($checks | Where-Object status -eq 'PASSED').Count
                not_applicable = @($checks | Where-Object status -eq 'NOT_APPLICABLE').Count
                results = $checks
            }
        }
    } finally {
        Get-ChildItem Env:LARP_* | ForEach-Object { Remove-Item "Env:$($_.Name)" }
        foreach ($name in $environment.Keys) { [Environment]::SetEnvironmentVariable($name, $environment[$name], 'Process') }
        $env:Path = $oldPath
        $env:CARGO_TERM_COLOR = $oldCargoColor
    }
}
