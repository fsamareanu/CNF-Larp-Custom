#Requires -Version 5.1

function Resolve-LarpGameRoot {
    param([string]$GameRoot, [string]$RepoRoot)

    if ([string]::IsNullOrWhiteSpace($GameRoot)) {
        $localPath = Join-Path $RepoRoot 'build/local-game-root.txt'
        if (Test-Path -LiteralPath $localPath -PathType Leaf) {
            $GameRoot = (Get-Content -LiteralPath $localPath -Raw).Trim()
        }
    }
    if ([string]::IsNullOrWhiteSpace($GameRoot)) {
        throw 'Specify -GameRoot or set the installation path in build/local-game-root.txt.'
    }
    $root = Get-Item -LiteralPath $GameRoot
    if (!$root.PSIsContainer -or $root.PSProvider.Name -ne 'FileSystem') { throw "Expected an installation folder: $GameRoot" }
    $root.FullName
}

function Assert-LarpPhysicalPath {
    param([string]$Path)
    $item = Get-Item -LiteralPath $Path -Force
    while ($item) {
        if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw "Unexpected deployment link: $($item.FullName)" }
        $item = if ($item.PSIsContainer) { $item.Parent } else { $item.Directory }
    }
}

function Get-LarpArtifactInventory {
    param([string]$Exe, [string]$Shaders)
    Assert-LarpPhysicalPath $Exe
    Assert-LarpPhysicalPath $Shaders
    $root = Get-Item -LiteralPath $Shaders -Force
    if (-not $root.PSIsContainer) { throw "Expected a shader directory: $Shaders" }
    $dirs = [Collections.Generic.Stack[string]]::new()
    $dirs.Push($root.FullName)
    $files = @(while ($dirs.Count) {
        foreach ($item in Get-ChildItem -LiteralPath ($dirs.Pop()) -Force) {
            if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw "Unexpected shader link: $($item.FullName)" }
            if ($item.PSIsContainer) { $dirs.Push($item.FullName); continue }
            [ordered]@{
                path = $item.FullName.Substring($root.FullName.Length + 1).Replace('\','/')
                sha256 = (Get-FileHash -LiteralPath $item.FullName -Algorithm SHA256).Hash
            }
        }
    })
    [ordered]@{
        larp_exe_sha256 = (Get-FileHash -LiteralPath $Exe -Algorithm SHA256).Hash
        shaders = @($files | Sort-Object { $_.path })
    }
}

function Assert-LarpArtifactInventory {
    param($Actual, $Expected, [string]$Location)
    if ($Actual.larp_exe_sha256 -ine $Expected.larp_exe_sha256) { throw "Executable checksum mismatch at $Location." }
    $hashes = @{}
    foreach ($entry in $Expected.shaders) {
        if (-not $entry.path -or $hashes.ContainsKey($entry.path) -or $entry.sha256 -notmatch '^[0-9a-fA-F]{64}$') {
            throw "Invalid shader inventory for $Location."
        }
        $hashes[$entry.path] = $entry.sha256
    }
    if ($Actual.shaders.Count -ne $hashes.Count) { throw "Shader inventory count mismatch at $Location." }
    foreach ($entry in $Actual.shaders) {
        if (-not $hashes.ContainsKey($entry.path) -or $hashes[$entry.path] -ine $entry.sha256) {
            throw "Shader checksum or path mismatch at $Location : $($entry.path)"
        }
    }
}

function Open-LarpDeploymentLock {
    param([string]$GameRoot)
    Assert-LarpPhysicalPath $GameRoot
    $path = Join-Path $GameRoot '.larp-update.lock'
    if (Test-Path -LiteralPath $path) { Assert-LarpPhysicalPath $path }
    try { [IO.FileStream]::new($path, 'OpenOrCreate', 'ReadWrite', 'None', 4096, 'DeleteOnClose') }
    catch { throw "Could not lock the updater for $GameRoot : $($_.Exception.Message)" }
}

function Assert-LarpClosed {
    if (Get-Process -Name larp -ErrorAction SilentlyContinue) { throw 'Close LARP before changing its installed runtime.' }
}

function Invoke-LarpRuntimeSwap {
    param(
        [string]$GameRoot, [string]$Exe, [string]$Shaders, $Expected,
        [ValidatePattern('^\d{8}-\d{6}-\d{3}-[0-9a-f]{12}$')][string]$SnapshotId, [string]$AttemptId,
        [ValidateSet('deploy','rollback')][string]$Operation = 'deploy',
        [string]$RestoredFrom = ''
    )
    Assert-LarpClosed
    Write-Host "[LARP summary context] Operation: $Operation | Immutable build snapshot: $SnapshotId | Attempt: $AttemptId"
    Enter-LarpBuildStage "Verify inputs for $Operation"
    Assert-LarpArtifactInventory (Get-LarpArtifactInventory $Exe $Shaders) $Expected $Exe
    $bin = Join-Path $GameRoot 'bin'
    $backups = Join-Path $GameRoot 'backups'
    $liveExe = Join-Path $bin 'larp.exe'
    $liveShaders = Join-Path $bin 'shader-replace'
    $before = Get-LarpArtifactInventory $liveExe $liveShaders
    if (Test-Path -LiteralPath $backups) { Assert-LarpPhysicalPath $backups }
    $backup = Join-Path $backups "$(Get-Date -Format 'yyyyMMdd-HHmmss-fff')-$Operation-$($SnapshotId.Substring($SnapshotId.Length - 12))"
    $pending = Join-Path $backup 'pending'
    if (Test-Path -LiteralPath $backup) { throw "Backup already exists: $backup" }
    Enter-LarpBuildStage "Stage runtime and back up existing files for $Operation"
    New-Item -ItemType Directory -Path $pending | Out-Null
    Assert-LarpPhysicalPath $pending
    $stagedExe = Join-Path $pending 'larp.exe'
    $stagedShaders = Join-Path $pending 'shader-replace'
    $savedExe = Join-Path $backup 'larp.exe'
    $savedShaders = Join-Path $backup 'shader-replace'
    Copy-Item -LiteralPath $Exe -Destination $stagedExe
    Copy-Item -LiteralPath $Shaders -Destination $stagedShaders -Recurse
    Assert-LarpArtifactInventory (Get-LarpArtifactInventory $stagedExe $stagedShaders) $Expected $pending
    Assert-LarpClosed
    try {
        Move-Item -LiteralPath $liveExe -Destination $savedExe
        Move-Item -LiteralPath $liveShaders -Destination $savedShaders
        Move-Item -LiteralPath $stagedShaders -Destination $liveShaders
        Move-Item -LiteralPath $stagedExe -Destination $liveExe
        Enter-LarpBuildStage "Verify installed runtime and backup after $Operation"
        $installed = Get-LarpArtifactInventory $liveExe $liveShaders
        Assert-LarpArtifactInventory $installed $Expected $bin
        Assert-LarpArtifactInventory (Get-LarpArtifactInventory $savedExe $savedShaders) $before $backup
        $receipt = [ordered]@{
            schema_version = 1; operation = $Operation; snapshot_id = $SnapshotId; attempt_id = $AttemptId
            completed_utc = [DateTime]::UtcNow.ToString('o'); game_root = $GameRoot
            installed = $installed; previous = $before; restored_from = $RestoredFrom
        }
        $tempReceipt = Join-Path $pending 'deployment.json'
        [IO.File]::WriteAllText($tempReceipt, ($receipt | ConvertTo-Json -Depth 8), [Text.UTF8Encoding]::new($false))
        Move-Item -LiteralPath $tempReceipt -Destination (Join-Path $backup 'deployment.json')
    } catch {
        $failure = $_
        $restoreErrors = @(foreach ($item in @(
            @{ Saved = $savedExe; Live = $liveExe; Pending = $stagedExe }
            @{ Saved = $savedShaders; Live = $liveShaders; Pending = $stagedShaders }
        )) {
            try {
                if (Test-Path -LiteralPath $item.Saved) {
                    if (Test-Path -LiteralPath $item.Live) { Move-Item -LiteralPath $item.Live -Destination $item.Pending }
                    Move-Item -LiteralPath $item.Saved -Destination $item.Live
                }
            } catch { $_.Exception.Message }
        })
        try { Assert-LarpArtifactInventory (Get-LarpArtifactInventory $liveExe $liveShaders) $before $bin }
        catch { $restoreErrors += $_.Exception.Message }
        if ($restoreErrors.Count) { throw "Runtime swap failed: $failure. Recovery at $backup : $($restoreErrors -join ' | ')" }
        throw "Runtime swap failed and the previous runtime was restored and verified: $failure"
    }
    Remove-Item -LiteralPath $pending -ErrorAction SilentlyContinue
    Write-Host "Verified installed executable SHA-256 $($installed.larp_exe_sha256) and $($installed.shaders.Count) shader files."
    Write-Host "Verified rollback backup: $backup"
    Write-Host "[LARP summary context] Verified operation receipt: $(Join-Path $backup 'deployment.json')"
}
