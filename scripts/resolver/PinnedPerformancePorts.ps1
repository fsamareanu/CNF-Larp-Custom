#Requires -Version 5.1

function Invoke-LarpPinnedPerformancePorts {
    param([string]$RepoRoot, $Attempt, [string[]]$GitIdentity)

    $config = Get-Content -LiteralPath (Join-Path $RepoRoot 'configuration/pinned-performance-ports.json') -Raw | ConvertFrom-Json
    $tree = (Invoke-Checked git @('rev-parse','HEAD^{tree}')).Trim()
    if ($config.schema -ne 1 -or $Attempt.id -cne $config.attempt -or $Attempt.main -cne $config.upstream -or $tree -cne $config.tree) {
        throw 'The approved performance ports require the exact validated attempt and source tree.'
    }
    if ((Invoke-Checked git @('rev-parse',"$($config.source)^{tree}")).Trim() -cne $tree) {
        throw 'The archived baseline commit does not match the reconstructed tree.'
    }
    Assert-LarpPatchArchives $Attempt $RepoRoot
    Invoke-Checked git @('switch','--detach',$config.source) | Out-Host
    Write-Host "[LARP summary context] Port baseline: $($config.source) on $($config.upstream)."

    $index = Get-Content -LiteralPath (Join-Path $RepoRoot 'configuration/patch-archive-index.json') -Raw | ConvertFrom-Json
    foreach ($port in $config.ports) {
        Enter-LarpBuildStage "Apply pinned port $($port.id)"
        $row = @($index.selected | Where-Object { $_.id -ceq $port.id -and $_.head -ceq $port.head -and $_.archive -ceq $port.archive })
        $path = if ($port.compat) { $port.compat } else { $port.archive }
        if ($row.Count -ne 1 -or @($index.files | Where-Object path -ceq $path).Count -ne 1) {
            throw "Missing verified archive or compatibility patch for $($port.id)."
        }
        $patch = Join-Path $RepoRoot $path
        Invoke-Checked git @('apply','--check','--index','--',$patch) | Out-Host
        Invoke-Checked git @('apply','--index','--',$patch) | Out-Host
        Assert-LarpMergeResolved
        Invoke-Checked git ($GitIdentity + @('commit','-m',"Apply $($port.id)",'-m',"Source: $($port.repository)@$($port.head) (base $($port.base)).")) | Out-Host
        Write-Host "[LARP summary context] Integrated $($port.repository)@$($port.head) via $path."
    }
    return $config
}

function Confirm-LarpPinnedPortTests {
    param($Ports, $Validation)
    foreach ($port in $Ports.ports) {
        foreach ($test in $port.test) {
            if ($test -cnotin $Validation.workspace.passed_tests) { throw "Pinned performance ports require passing regression $test." }
            Write-Host "Passed pinned port regression: $test"
        }
    }
}

function Assert-LarpPinnedPortShaders {
    param($Ports, [string]$ShaderRoot)
    $names = @(Get-ChildItem -LiteralPath $ShaderRoot -Recurse -File -Filter '*.dxil' | Select-Object -ExpandProperty Name)
    foreach ($port in $Ports.ports) {
        foreach ($shader in $port.shaders) {
            if ("$shader.compute.dxil" -cnotin $names) { throw "Pinned port replacement shader missing: $shader." }
        }
    }
}
