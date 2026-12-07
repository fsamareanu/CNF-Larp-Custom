#Requires -Version 5.1

function Write-LarpPerformanceDiscovery {
    param([string]$InventoryPath)
    Enter-LarpBuildStage 'Report performance discovery'
    $inventory = Get-Content -LiteralPath $InventoryPath -Raw | ConvertFrom-Json
    if ($inventory.schema_version -ne 1) { throw 'Unsupported performance candidate inventory schema.' }
    $review = $inventory.latest_discovery
    if ($null -eq $review) {
        Write-Host 'Performance discovery has no recorded scan. The inventory contains historical decisions only.'
        return
    }

    Write-Host "Performance discovery $($review.reviewed_utc) against integrated source $($review.baseline)"
    foreach ($source in $review.sources) {
        Write-Host "$($source.url) at $($source.main): $($source.coverage)"
    }
    Write-Host $review.summary
    foreach ($recommendation in $review.recommendations) {
        $candidate = @($inventory.candidates | Where-Object url -ceq $recommendation.url)
        $revision = @($candidate.revisions | Where-Object sha -ceq $recommendation.sha)
        if ($candidate.Count -ne 1 -or $revision.Count -ne 1 -or $candidate[0].revisions[-1].sha -cne $recommendation.sha -or
            $revision[0].status -cne 'REVIEWED' -or
            $recommendation.sha -cnotmatch '^[a-f0-9]{40}$') {
            throw "Invalid or outdated performance recommendation for $($recommendation.url)."
        }
        $item = $revision[0]
        Write-Host "[$($item.priority)] $($recommendation.url) at $($item.sha) | approval pending"
        Write-Host "  Expected benefit: $($item.benefit)"
        Write-Host "  Evidence [$($item.evidence.kind)]: $($item.evidence.summary)"
        Write-Host "  Compatibility and dependencies: $($item.compatibility)"
        Write-Host "  Risks: $($item.risks)"
        Write-Host "  Recommendation: $($item.recommendation)"
    }
    if (-not $review.recommendations) { Write-Host 'No candidates are pending approval in the recorded scan.' }
}
