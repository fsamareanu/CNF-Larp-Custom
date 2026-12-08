#Requires -Version 5.1
# The release ref supplies provenance only. The six groups use reviewed source
# patches so unrelated DILIH defaults and its Git ancestry cannot enter the tree.
$larpDilih123Groups = @(
    [ordered]@{ name = 'shadow'; commits = @('bf0388970f091445d31107907a134f4e604d4e3f') }
    [ordered]@{ name = 'recording'; commits = @('816a9f344e363b5c36d5cddcdc1f2f68c1b51da5', '55b60caf24c37ece40e519ee8ff40b5e71145167') }
    [ordered]@{ name = 'copy-slabs'; commits = @('c855339ac20b7cd0997ca6aa0d7efc361d1c6f24', '20cbd3019770afda259fad042be3f10327a071de', '960c12eab66238f2c242b65e94e47195fb10de4e') }
    [ordered]@{ name = 'buffer-ahead'; commits = @('d5fc975a700c10f6b2665ab0fce5a1548a0684fa') }
    [ordered]@{ name = 'memory'; commits = @('0e91412e88a2e4a9b72cde8cafeb7957e6ca3da1', '8ecec635e2bd5cebbf8df90f290429a0d67b5fbd', '1fcb30a3fe8c7118327cc17aeb5fbcbbaef22173') }
    [ordered]@{ name = 'dlss-finite'; commits = @('f867ab9d316eac4f80a9da5206a57c7ab1545361') }
)

$larpDilih124Groups = @(
    [ordered]@{ name = 'dstorage'; commits = @('ccc884247e53dfd8da05744179a3b740f9712802') }
    [ordered]@{ name = 'heap-ahead'; commits = @('802efb97a0408dbbf85cbe9a33bdebe1a46686df', '9ec0a3aef54d2a52da919e1b0901d17aa3f8a833') }
)

function Update-LarpDilihShutdownReportPatch {
    param([string]$Patch,[string]$Report,[string]$PreviousReport)
    $path = 'crates/larp-gpu/src/pipeline.rs'
    $pipeline = (Get-Content -LiteralPath $path -Raw).Replace("`r`n","`n")
    $context = "pub fn save_pipeline_cache() {`n"
    if ($PreviousReport) { $context += "    $PreviousReport`n" }
    if (-not $pipeline.Contains($context + "    blobs::end();`n    pack::flush();")) { return $Patch }

    $section = Get-LarpFrozenPatchSection $Patch $path
    if (-not $section -or -not $section.Contains("+    $Report`n     make::prefetch::stop();`n")) {
        throw "Unexpected shutdown report patch for $Report"
    }
    $header = [regex]::Match($section,'(?m)^@@ -\d+,6 \+\d+,7 @@')
    if (-not $header.Success) { throw 'Unexpected shutdown report hunk header.' }
    $repaired = Set-LarpUniqueText $section $header.Value ($header.Value -replace ',6 ', ',5 ' -replace ',7 @@', ',6 @@')
    $repaired = Set-LarpUniqueText $repaired "     make::prefetch::stop();`n" ''
    Write-Host "Preserved $Report alongside the current cache cleanup."
    return (Set-LarpUniqueText $Patch $section $repaired)
}

function Invoke-LarpDilihReleasePorts {
    param([string[]]$Pinned, $Audit, [string[]]$GitIdentity, [string]$RepoRoot, [string]$Release, [object[]]$Groups)
    foreach ($group in $Groups) {
        $members = @($group.commits | Where-Object { $_ -cin $Pinned })
        if (-not $members.Count) { continue }
        if ($members.Count -ne $group.commits.Count) { throw "Incomplete pinned group $($group.name)." }
        $ids = @($members | ForEach-Object { "fork-$_" })
        $decisions = @($Audit.integrations | Where-Object { $_.id -cin $ids })
        if ($decisions.Count -ne $ids.Count) { throw "Incomplete audit for $($group.name)." }
        $retained = @($decisions | Where-Object action -ceq 'retain')
        Enter-LarpBuildStage "Integrate DILIH $Release $($group.name)"
        if (-not $retained.Count) {
            foreach ($id in $ids) {
                if (Test-LarpRetainIntegration $id $Audit $GitIdentity $RepoRoot) {
                    throw "Unexpected retain decision for $id."
                }
            }
            continue
        }
        if ($retained.Count -ne $ids.Count) {
            throw "Mixed audit decisions require a reviewed replacement for the complete $($group.name) group."
        }

        $patch = Join-Path $RepoRoot "patches/standalone/RicerBoy/DropItLikeItsHot/compat-$($group.commits[0])/compat-$($group.commits[0]).patch"
        if (Invoke-Checked git @('status','--porcelain')) { throw "Source must be clean before $($group.name)." }
        $tmp = [IO.Path]::GetTempFileName()
        try {
            $text = [IO.File]::ReadAllText($patch).Replace("`r`n", "`n")
            $adapter = [IO.Path]::ChangeExtension($patch,'.ps1')
            if (Test-Path -LiteralPath $adapter -PathType Leaf) {
                $text = & $adapter $text
            }
            [IO.File]::WriteAllText($tmp, $text, [Text.UTF8Encoding]::new($false))
            $paths = @(Invoke-LarpLoggedCommand git @('apply','--numstat','--',$tmp) -CaptureOutput |
                ForEach-Object { ($_ -split "`t")[-1] })
            if ($LASTEXITCODE -ne 0 -or -not $paths.Count -or @($paths | Where-Object { $_ -cnotmatch '^(crates|apps)/[a-zA-Z0-9_./-]+\.rs$' }).Count) {
                throw "Unexpected paths in $patch."
            }
            try {
                Invoke-LarpLoggedCommand git @('apply','--check','--index','--',$tmp)
                if ($LASTEXITCODE -eq 0) {
                    Invoke-Checked git @('apply','--index','--',$tmp) | Out-Host
                } else {
                    try {
                        Invoke-Checked git @('apply','--3way','--index','--',$tmp) | Out-Host
                    } catch {
                        $mergeError = $_
                        $hostPath = 'crates/larp-gpu/src/host.rs'
                        $conflicts = @(Invoke-Checked git @('diff','--name-only','--diff-filter=U'))
                        $storagePath = 'crates/larp-hle/src/modules/dstorage.rs'
                        if ($group.name -ceq 'dstorage' -and $conflicts.Count -eq 1 -and $conflicts[0] -ceq $storagePath) {
                            $full = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($storagePath)
                            $source = [IO.File]::ReadAllText($full).Replace("`r`n", "`n")
                            $blocks = @(Get-LarpConflictBlocks $source)
                            $drain = 'for command in lane.unsubmitted.drain(..) {'
                            $take = 'for command in std::mem::take(&mut lane.unsubmitted) {'
                            if (-not $blocks.Count) { throw $mergeError }
                            $resolved = $source
                            foreach ($block in $blocks) {
                                $ours = $block.Groups[1].Value
                                $incoming = $block.Groups[2].Value
                                if ($ours.Trim() -ceq $drain -and $incoming -cmatch 'let mut batch = before;' -and
                                    [regex]::Matches($incoming,[regex]::Escape($take)).Count -eq 1) {
                                    $merged = $incoming.Replace($take,$drain)
                                } elseif ($ours.Trim() -ceq "use std::os::windows::io::{AsRawHandle, FromRawHandle};`nuse std::sync::atomic::{AtomicBool, AtomicI32, AtomicU32, Ordering};" -and
                                          $incoming.Trim() -ceq "use std::os::windows::io::FromRawHandle;`nuse std::sync::atomic::{AtomicBool, AtomicI32, AtomicU32, AtomicUsize, Ordering};") {
                                    $merged = $ours.Replace('AtomicU32, Ordering','AtomicU32, AtomicUsize, Ordering')
                                } elseif ($ours -cmatch 'fn concurrent_reads_of_a_file_take_handles_of_their_own\(' -and
                                          $ours -cmatch 'fn a_file_that_cannot_be_reopened_reads_through_its_own_handle\(' -and
                                          $incoming -cmatch 'static GLOBAL_SCHEDULER: Mutex<\(\)> = Mutex::new\(\(\)\);' -and
                                          $incoming -cnotmatch '(?m)^\s*fn ') {
                                    $merged = $ours.TrimEnd() + "`n`n" + $incoming
                                } else { throw $mergeError }
                                $resolved = $resolved.Replace($block.Value,$merged)
                            }
                            [IO.File]::WriteAllText($full,$resolved,[Text.UTF8Encoding]::new($false))
                            Invoke-Checked git @('add','--',$storagePath) | Out-Host
                            Write-Host 'Preserved upstream submit buffer reuse and DILIH scheduler batch boundaries.'
                        } else {
                            if ($group.name -cne 'heap-ahead' -or $conflicts.Count -ne 1 -or $conflicts[0] -cne $hostPath) { throw $mergeError }
                            $full = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($hostPath)
                            $text = [IO.File]::ReadAllText($full).Replace("`r`n", "`n")
                            $block = @(Get-LarpConflictBlocks $text)
                            if ($block.Count -ne 1 -or $block[0].Groups[1].Value.Trim() -cne 'crate::copyslab::report();' -or
                                $block[0].Groups[2].Value.Trim() -cne 'crate::heaps::ahead_report();') { throw $mergeError }
                            [IO.File]::WriteAllText($full, $text.Replace($block[0].Value, ($block[0].Groups[1].Value + $block[0].Groups[2].Value)), [Text.UTF8Encoding]::new($false))
                            Invoke-Checked git @('add','--',$hostPath) | Out-Host
                            Write-Host 'Preserved both copy-slab and heap-ahead meter reports.'
                        }
                    }
                }
                Assert-LarpMergeResolved
                $sources = ($members | ForEach-Object { "RicerBoy/DropItLikeItsHot@$_" }) -join ", "
                Invoke-Checked git ($GitIdentity + @('commit','-m',"Port DILIH $Release $($group.name)",'-m',"Sources: $sources (GPL-3.0-or-later).")) | Out-Host
            } catch {
                Invoke-LarpLoggedCommand git @('diff','--cc','--no-ext-diff')
                $tracked = @(Invoke-Checked git @('ls-tree','-r','--name-only','HEAD','--') | Where-Object { $_ -cin $paths })
                if ($tracked.Count) { Invoke-Checked git (@('restore','--source=HEAD','--staged','--worktree','--') + $tracked) | Out-Host }
                foreach ($path in $paths | Where-Object { $_ -cnotin $tracked }) {
                    if (Test-Path -LiteralPath $path) { Invoke-Checked git @('rm','-f','--',$path) | Out-Host }
                }
                throw
            }
        } finally {
            Remove-Item -LiteralPath $tmp -Force
        }
    }
}

function Invoke-LarpPinnedPipelineCompatibility {
    param([string[]]$GitIdentity, [string]$RepoRoot)
    # Legacy pinned builds still use the older catalog helpers.
    $catalog = [IO.File]::ReadAllText((Join-Path (Get-Location).Path 'crates/larp-gpu/src/pipeline/created.rs'))
    if (-not $catalog.Contains('fn container_bytes_in(dir: &Path)')) { return }
    Enter-LarpBuildStage 'Adapt offline catalog and pipeline tests'
    $patch = Join-Path $RepoRoot 'patches/standalone/RicerBoy/DropItLikeItsHot/compat-bf0388970f091445d31107907a134f4e604d4e3f/compat-bf0388970f091445d31107907a134f4e604d4e3f-pipeline.patch'
    $options = @('apply','--index')
    $blobs = Get-Content -LiteralPath 'crates/larp-gpu/src/pipeline/blobs.rs' -Raw
    if (-not $blobs.Contains('fn keep_with_sender(')) {
        # Upstream already retains memory-only blobs. These three hunks adapt
        # the writer-budget implementation and tests from historical #1413.
        $options += @('--exclude=crates/larp-gpu/src/pipeline/blobs.rs', '--exclude=crates/larp-gpu/src/pipeline/blobs/tests.rs', '--exclude=crates/larp-gpu/src/pipeline/make.rs')
    }
    Invoke-Checked git ($options + @('--',$patch)) | Out-Host
    Assert-LarpMergeResolved
    Invoke-Checked git ($GitIdentity + @('commit','-m','Adapt offline catalog and regression helpers to pinned pipeline APIs')) | Out-Host
}
