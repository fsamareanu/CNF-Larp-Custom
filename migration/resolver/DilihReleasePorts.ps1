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

function Invoke-LarpDilih123Ports {
    param([string[]]$Pinned, $Audit, [string[]]$GitIdentity, [string]$MigrationRoot)
    foreach ($group in $larpDilih123Groups) {
        $members = @($group.commits | Where-Object { $_ -cin $Pinned })
        if (-not $members.Count) { continue }
        if ($members.Count -ne $group.commits.Count) { throw "Incomplete pinned group $($group.name)." }
        $ids = @($members | ForEach-Object { "fork-$_" })
        $decisions = @($Audit.integrations | Where-Object { $_.id -cin $ids })
        if ($decisions.Count -ne $ids.Count) { throw "Incomplete audit for $($group.name)." }
        $retained = @($decisions | Where-Object action -ceq 'retain')
        Enter-LarpBuildStage "Integrate DILIH 1.2.3 $($group.name)"
        if (-not $retained.Count) {
            foreach ($id in $ids) {
                if (Test-LarpRetainIntegration $id $Audit $GitIdentity $MigrationRoot) {
                    throw "Unexpected retain decision for $id."
                }
            }
            continue
        }
        if ($retained.Count -ne $ids.Count) {
            throw "Mixed audit decisions require a reviewed replacement for the complete $($group.name) group."
        }

        $patch = Join-Path $MigrationRoot "ports\DILIH-v1.2.3-$($group.name).patch"
        if (Invoke-Checked git @('status','--porcelain')) { throw "Source must be clean before $($group.name)." }
        $tmp = [IO.Path]::GetTempFileName()
        try {
            [IO.File]::WriteAllText($tmp, [IO.File]::ReadAllText($patch).Replace("`r`n", "`n"), [Text.UTF8Encoding]::new($false))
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
                    Invoke-Checked git @('apply','--3way','--index','--',$tmp) | Out-Host
                }
                Assert-LarpMergeResolved
                $sources = ($members | ForEach-Object { "RicerBoy/DropItLikeItsHot@$_" }) -join ", "
                Invoke-Checked git ($GitIdentity + @('commit','-m',"Port DILIH 1.2.3 $($group.name)",'-m',"Sources: $sources (GPL-3.0-or-later).")) | Out-Host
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
    param([string[]]$GitIdentity, [string]$MigrationRoot)
    # Legacy pinned builds still use the older catalog helpers.
    $catalog = [IO.File]::ReadAllText((Join-Path (Get-Location).Path 'crates/larp-gpu/src/pipeline/created.rs'))
    if (-not $catalog.Contains('fn container_bytes_in(dir: &Path)')) { return }
    Enter-LarpBuildStage 'Adapt offline catalog and pipeline tests'
    $patch = Join-Path $MigrationRoot 'ports\DILIH-v1.2.3-pipeline-compatibility.patch'
    Invoke-Checked git @('apply','--index','--',$patch) | Out-Host
    Assert-LarpMergeResolved
    Invoke-Checked git ($GitIdentity + @('commit','-m','Adapt offline catalog and regression helpers to pinned pipeline APIs')) | Out-Host
}
