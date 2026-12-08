#Requires -Version 5.1
# Exact Git-object recovery. Never synthesize history or guess at missing revisions.
function Invoke-LarpBackupGit {
    param([string[]]$Arguments)
    $previous = $ErrorActionPreference
    try {
        $ErrorActionPreference = 'Continue'
        $PSNativeCommandUseErrorActionPreference = $false
        $result = @(& git @Arguments 2>&1)
        $exit = $LASTEXITCODE
    } finally { $ErrorActionPreference = $previous }
    if ($exit -ne 0) { throw "git $($Arguments -join ' ') failed ($exit): $($result -join ' ')" }
    foreach ($line in $result) { [string]$line }
}
function Test-LarpBackupGit {
    param([string[]]$Arguments)
    try { Invoke-LarpBackupGit $Arguments | Out-Null; return $true } catch { return $false }
}
function Get-LarpInputRefs {
    param($Inputs)
    if ($Inputs.schema -ne 1) { throw 'Unsupported input backup schema.' }
    $upstream = 'https://github.com/larpcity/larp.git'
    $dilih = 'https://github.com/RicerBoy/DropItLikeItsHot.git'
    $refs = @(
        [pscustomobject]@{ dest = 'refs/remotes/origin/main'; commit = $Inputs.main; repository = $upstream }
        [pscustomobject]@{ dest = 'refs/larp-updater/dilih/pr/205'; commit = $Inputs.fork205; repository = $dilih }
        foreach ($pr in $Inputs.prs) {
            if ([string]$pr.number -cnotmatch '^[1-9][0-9]{0,8}$') { throw 'Invalid upstream PR number.' }
            [pscustomobject]@{ dest = "refs/remotes/origin/pr/$($pr.number)"; commit = $pr.commit; repository = $upstream }
        }
        foreach ($pr in $Inputs.fork_prs) {
            if ([string]$pr.number -cnotmatch '^[1-9][0-9]{0,8}$') { throw 'Invalid fork PR number.' }
            [pscustomobject]@{ dest = "refs/larp-updater/dilih/pr/$($pr.number)"; commit = $pr.commit; repository = $dilih }
        }
        foreach ($commit in (@($Inputs.dilih) + @($Inputs.extra))) {
            [pscustomobject]@{ dest = "refs/larp-updater/dilih/$commit"; commit = $commit; repository = $dilih }
        }
        if ($Inputs.dlss_rr -ceq 'fd57ece24c0cdc07cedf6851964406d573a682c2') {
            [pscustomobject]@{ dest = 'refs/larp-updater/rickestrickster/dlss-rr'; commit = $Inputs.dlss_rr; repository = 'https://github.com/rickestrickster/larp.git' }
        }
        if ($Inputs.present_wait) {
            [pscustomobject]@{ dest = 'refs/larp-updater/lynat1k/present-wait'; commit = $Inputs.present_wait; repository = 'https://github.com/Lynat1k/larp.git' }
        }
    )
    if (-not $refs.Count -or @($refs.dest | Select-Object -Unique).Count -ne $refs.Count) { throw 'Invalid or duplicate backup refs.' }
    foreach ($row in $refs) {
        if ($row.commit -cnotmatch '^[a-f0-9]{40}$') { throw "Invalid backup commit: $($row.dest)" }
        $row
    }
}
function Get-LarpInputBundlePath {
    param($Inputs,[string]$RepoRoot)
    $refs = @(Get-LarpInputRefs $Inputs)
    $identity = (($refs | Sort-Object dest | ForEach-Object { "$($_.dest) $($_.commit)" }) -join "`n") + "`n"
    $sha = [Security.Cryptography.SHA256]::Create()
    try { $key = [BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($identity))).Replace('-','').ToLowerInvariant() }
    finally { $sha.Dispose() }
    Join-Path (Join-Path $RepoRoot 'backups') "inputs-$key.bundle"
}
function Get-LarpArchiveBlobHash {
    param([byte[]]$Bytes)
    $sha = [Security.Cryptography.SHA1]::Create()
    $stream = [IO.MemoryStream]::new()
    try {
        $header = [Text.Encoding]::ASCII.GetBytes("blob $($Bytes.Length)" + [char]0)
        $stream.Write($header,0,$header.Length)
        $stream.Write($Bytes,0,$Bytes.Length)
        $stream.Position = 0
        [BitConverter]::ToString($sha.ComputeHash($stream)).Replace('-','').ToLowerInvariant()
    } finally { $stream.Dispose(); $sha.Dispose() }
}
function Assert-LarpPatchArchives {
    param($Inputs,[string]$RepoRoot)
    $index = Get-Content -LiteralPath (Join-Path $RepoRoot 'configuration/patch-archive-index.json') -Raw | ConvertFrom-Json
    if ($index.schema -ne 2) { throw 'Unknown patch archive index schema.' }
    $required = @(
        foreach ($pr in $Inputs.prs) { @{ id = "upstream-pr-$($pr.number)"; head = $pr.commit } }
        foreach ($pr in $Inputs.fork_prs) { @{ id = "fork-pr-$($pr.number)"; head = $pr.commit } }
        @{ id = 'fork-pr-205'; head = $Inputs.fork205 }
        foreach ($commit in (@($Inputs.dilih) + @($Inputs.extra))) { @{ id = "fork-$commit"; head = $commit } }
        @{ id = 'dlss-rr'; head = $(if ($Inputs.dlss_rr) { $Inputs.dlss_rr } else { '5e7292bb73a159731933d811bf557787719bd534' }) }
        if ($Inputs.present_wait) { @{ id = 'present-wait-433'; head = $Inputs.present_wait } }
        if ($Inputs.prs.number -contains 1432 -and $Inputs.prs.number -contains 3157) {
            @{ id = 'wheelchair'; head = 'fd74c9f0f18d5c990b2b8f86d4a663f87ba72e07' }
        }
    )
    foreach ($row in $required) {
        $entry = @($index.selected | Where-Object { $_.id -ceq $row.id -and $_.head -ceq $row.head })
        if ($entry.Count -ne 1 -or $entry[0].archive -match '/compat-' -or
            @($index.files | Where-Object path -ceq $entry[0].archive).Count -ne 1) {
            throw "No archived patch for $($row.id) at $($row.head). Refresh the reviewed archive and index before integrating a moved head."
        }
    }
    if (@($index.files.path | Select-Object -Unique).Count -ne @($index.files).Count) { throw 'Duplicate patch archive entries.' }
    $utf8 = [Text.UTF8Encoding]::new($false,$true)
    foreach ($file in $index.files) {
        if ($file.path -cnotmatch '^patches/(?:standalone/)?[A-Za-z0-9][A-Za-z0-9_.-]*/[A-Za-z0-9][A-Za-z0-9_.-]*/(?:(compat-[A-Za-z0-9_-]+)/\1(?:-[A-Za-z0-9_-]+)?|PR[0-9]+|[a-f0-9]{40})\.patch$' -or
            $file.git_blob -cnotmatch '^[a-f0-9]{40}$') { throw 'Invalid patch archive entry.' }
        $path = Join-Path $RepoRoot $file.path
        if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { throw "Missing patch archive: $($file.path)" }
        $bytes = [IO.File]::ReadAllBytes($path)
        if ((Get-LarpArchiveBlobHash $bytes) -ceq $file.git_blob) { continue }
        # Accept only Git checkout line-ending conversion, never hunk changes.
        $lf = $utf8.GetString($bytes).Replace("`r`n","`n")
        if ((Get-LarpArchiveBlobHash ($utf8.GetBytes($lf))) -ceq $file.git_blob) { continue }
        if ((Get-LarpArchiveBlobHash ($utf8.GetBytes($lf.Replace("`n","`r`n")))) -ceq $file.git_blob) { continue }
        throw "Patch archive blob mismatch: $($file.path)"
    }
    Write-Host "Verified $($required.Count) selected input archives and $(@($index.files).Count) patch files."
}
function Test-LarpInputObjects {
    param($Inputs,[string]$SourceRoot)
    $refs = @(Get-LarpInputRefs $Inputs)
    if ((Invoke-LarpBackupGit @('-C',$SourceRoot,'rev-parse','--is-shallow-repository')) -ne 'false') { return $false }
    foreach ($row in $refs) {
        if (-not (Test-LarpBackupGit @('-C',$SourceRoot,'cat-file','-e',"$($row.commit)^{commit}"))) { return $false }
    }
    $heads = @($refs.commit | Select-Object -Unique)
    return (Test-LarpBackupGit (@('-C',$SourceRoot,'fsck','--connectivity-only','--no-reflogs','--no-dangling') + $heads))
}
function Assert-LarpBundleHeads {
    param($Inputs,[string]$Bundle,[string]$SourceRoot)
    $refs = @(Get-LarpInputRefs $Inputs)
    $advertised = @(Invoke-LarpBackupGit @('-C',$SourceRoot,'bundle','list-heads',$Bundle))
    if ($advertised.Count -ne $refs.Count) { throw 'Backup bundle ref inventory differs from pinned inputs.' }
    foreach ($row in $refs) {
        if ("$($row.commit) $($row.dest)" -cnotin $advertised) { throw "Backup bundle missing exact ref $($row.dest)." }
    }
}
function Assert-LarpSelfContainedBundle {
    param($Inputs,[string]$Bundle)
    $scratch = Join-Path ([IO.Path]::GetTempPath()) ('larp-bundle-verify-' + [guid]::NewGuid().ToString('N'))
    try {
        Invoke-LarpBackupGit @('init','--bare','--quiet',$scratch) | Out-Null
        Assert-LarpBundleHeads $Inputs $Bundle $scratch
        Invoke-LarpBackupGit @('-C',$scratch,'bundle','verify',$Bundle) | Out-Null
        Invoke-LarpBackupGit @('-C',$scratch,'bundle','unbundle',$Bundle) | Out-Null
        if (-not (Test-LarpInputObjects $Inputs $scratch)) { throw 'Bundle is not independently restorable.' }
    } finally { if (Test-Path -LiteralPath $scratch) { Remove-Item -LiteralPath $scratch -Recurse -Force } }
}
function Save-LarpInputBundle {
    param($Inputs,[string]$RepoRoot,[string]$SourceRoot)
    $path = Get-LarpInputBundlePath $Inputs $RepoRoot
    if (Test-Path -LiteralPath $path -PathType Leaf) {
        Assert-LarpSelfContainedBundle $Inputs $path
        Write-Host "Input backup already exists: $path"
        return $path
    }
    $refs = @(Get-LarpInputRefs $Inputs)
    foreach ($row in $refs) {
        if ((Invoke-LarpBackupGit @('-C',$SourceRoot,'rev-parse',$row.dest)) -cne $row.commit) { throw "Cannot back up drifted ref $($row.dest)." }
    }
    if (-not (Test-LarpInputObjects $Inputs $SourceRoot)) { throw 'Cannot create complete backup from missing or shallow history.' }
    [void][IO.Directory]::CreateDirectory((Split-Path -Parent $path))
    $tmp = "$path.$([guid]::NewGuid().ToString('N')).tmp"
    try {
        Invoke-LarpBackupGit (@('-C',$SourceRoot,'bundle','create',$tmp) + @($refs.dest)) | Out-Null
        Assert-LarpSelfContainedBundle $Inputs $tmp
        [IO.File]::Move($tmp,$path)
        Write-Host "Verified self-contained input backup: $path"
    } finally { if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp -Force } }
    return $path
}
# Chunked publication preserves the exact bundle bytes; no Git blob exceeds 64 MiB.
function Split-LarpInputBundle {
    param([string]$Bundle,[string]$Directory,[ValidateRange(1,67108864)][int]$PartBytes = 67108864)
    if (Test-Path -LiteralPath $Directory) { throw 'Chunk output directory must be new.' }
    [void][IO.Directory]::CreateDirectory($Directory)
    $parts = @()
    $buffer = New-Object byte[] (1MB)
    $inputFile = [IO.File]::OpenRead($Bundle)
    try {
        while ($inputFile.Position -lt $inputFile.Length) {
            $name = 'part-{0:D6}.bin' -f $parts.Count
            $path = Join-Path $Directory $name
            $remaining = [Math]::Min([long]$PartBytes,$inputFile.Length - $inputFile.Position)
            $output = [IO.File]::Open($path,[IO.FileMode]::CreateNew)
            try {
                while ($remaining -gt 0) {
                    $n = $inputFile.Read($buffer,0,[int][Math]::Min($buffer.Length,$remaining))
                    if ($n -le 0) { throw 'Unexpected end of bundle.' }
                    $output.Write($buffer,0,$n)
                    $remaining -= $n
                }
            } finally { $output.Dispose() }
            $parts += [ordered]@{ name = $name; bytes = (Get-Item -LiteralPath $path).Length; sha256 = (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash.ToLowerInvariant() }
        }
    } finally { $inputFile.Dispose() }
    if (-not $parts.Count) { throw 'Empty bundle.' }
    $manifest = [ordered]@{ schema = 1; bundle = [IO.Path]::GetFileName($Bundle); bytes = (Get-Item -LiteralPath $Bundle).Length; sha256 = (Get-FileHash -LiteralPath $Bundle -Algorithm SHA256).Hash.ToLowerInvariant(); parts = $parts }
    [IO.File]::WriteAllText((Join-Path $Directory 'manifest.json'),($manifest | ConvertTo-Json -Depth 6),[Text.UTF8Encoding]::new($false))
}

function Join-LarpInputBundle {
    param([string]$Directory,[string]$Bundle,[string]$ExpectedName = [IO.Path]::GetFileName($Bundle))
    $m = Get-Content -LiteralPath (Join-Path $Directory 'manifest.json') -Raw | ConvertFrom-Json
    if ($m.schema -ne 1 -or $m.bundle -cne $ExpectedName -or $m.sha256 -cnotmatch '^[a-f0-9]{64}$' -or $m.bytes -le 0 -or -not @($m.parts).Count) { throw 'Invalid chunk manifest.' }
    if (Test-Path -LiteralPath $Bundle) { throw 'Refusing to overwrite a bundle.' }
    $temp = "$Bundle.$([guid]::NewGuid().ToString('N')).tmp"
    try {
        $out = [IO.File]::Open($temp,[IO.FileMode]::CreateNew)
        try {
            $i = 0
            foreach ($p in $m.parts) {
                $expected = 'part-{0:D6}.bin' -f $i
                if ($p.name -cne $expected -or $p.bytes -le 0 -or $p.bytes -gt 64MB -or $p.sha256 -cnotmatch '^[a-f0-9]{64}$') { throw 'Invalid chunk order or metadata.' }
                $path = Join-Path $Directory $expected
                if ((Get-Item -LiteralPath $path -ErrorAction Stop).Length -ne $p.bytes -or (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash -ine $p.sha256) { throw "Chunk integrity failure: $expected" }
                $in = [IO.File]::OpenRead($path)
                try { $in.CopyTo($out) } finally { $in.Dispose() }
                $i++
            }
        } finally { $out.Dispose() }
        if ((Get-Item -LiteralPath $temp).Length -ne $m.bytes -or (Get-FileHash -LiteralPath $temp -Algorithm SHA256).Hash -ine $m.sha256) { throw 'Reassembled bundle integrity failure.' }
        [IO.File]::Move($temp,$Bundle)
    } finally { if (Test-Path -LiteralPath $temp) { Remove-Item -LiteralPath $temp -Force } }
}

function Find-LarpPublishedBundleEntry {
    param([string]$RepoRoot,[string]$ArchiveRef,[string]$Name)
    foreach ($dir in @('backups','migration/backups')) {
        $relative = "$dir/$Name"
        if (Test-LarpBackupGit @('-C',$RepoRoot,'cat-file','-e',"${ArchiveRef}:$relative.parts/manifest.json")) {
            return @{ path = "$relative.parts"; chunked = $true }
        }
        if (Test-LarpBackupGit @('-C',$RepoRoot,'cat-file','-e',"${ArchiveRef}:$relative")) {
            return @{ path = $relative; chunked = $false }
        }
    }
}

function Import-LarpPublishedBundle {
    param([string]$Bundle,[string]$RepoRoot)
    $name = [IO.Path]::GetFileName($Bundle)
    $archiveRef = 'refs/remotes/origin/archive/frozen-inputs'
    $entry = Find-LarpPublishedBundleEntry $RepoRoot $archiveRef $name
    if (-not $entry) {
        if (-not (Test-LarpBackupGit @('-C',$RepoRoot,'fetch','--no-tags','origin',"+refs/heads/archive/frozen-inputs:$archiveRef"))) { return $false }
        $entry = Find-LarpPublishedBundleEntry $RepoRoot $archiveRef $name
    }
    if (-not $entry) { return $false }
    $scratch = Join-Path ([IO.Path]::GetTempPath()) ('larp-bundle-import-' + [guid]::NewGuid().ToString('N'))
    [void][IO.Directory]::CreateDirectory($scratch)
    try {
        $zip = Join-Path $scratch 'backup.zip'
        Invoke-LarpBackupGit @('-C',$RepoRoot,'archive','--format=zip',"--output=$zip",$archiveRef,$entry.path) | Out-Null
        $out = Join-Path $scratch 'out'
        Expand-Archive -LiteralPath $zip -DestinationPath $out
        [void][IO.Directory]::CreateDirectory((Split-Path -Parent $Bundle))
        if ($entry.chunked) { Join-LarpInputBundle (Join-Path $out $entry.path) $Bundle }
        else { [IO.File]::Copy((Join-Path $out $entry.path),$Bundle,$false) }
        Write-Host "Recovered input bundle from custom repository archive branch: $Bundle"
        return $true
    } finally { Remove-Item -LiteralPath $scratch -Recurse -Force }
}
function Fetch-LarpExactInputObjects {
    param($Inputs,[string]$SourceRoot)
    $refs = @(Get-LarpInputRefs $Inputs)
    foreach ($group in ($refs | Group-Object repository)) {
        $missing = @($group.Group | Where-Object {
            -not (Test-LarpBackupGit @('-C',$SourceRoot,'cat-file','-e',"$($_.commit)^{commit}"))
        })
        if (-not $missing.Count) { continue }
        $specs = @($missing.commit | Select-Object -Unique | ForEach-Object { "+$($_):refs/larp-updater/recovery/$_" })
        try { Invoke-LarpBackupGit (@('-C',$SourceRoot,'fetch','--atomic','--no-tags',$group.Name) + $specs) | Out-Null }
        catch { Write-Warning "Exact-object fetch failed for $($group.Name): $_" }
    }
}
function Restore-LarpInputObjects {
    param($Inputs,[string]$RepoRoot,[string]$SourceRoot)
    if (Test-LarpInputObjects $Inputs $SourceRoot) { Write-Host 'Using complete cached pinned Git objects.'; return }
    $bundle = Get-LarpInputBundlePath $Inputs $RepoRoot
    if (-not (Test-Path -LiteralPath $bundle -PathType Leaf)) { Import-LarpPublishedBundle $bundle $RepoRoot | Out-Null }
    if (Test-Path -LiteralPath $bundle -PathType Leaf) {
        Assert-LarpSelfContainedBundle $Inputs $bundle
        Invoke-LarpBackupGit @('-C',$SourceRoot,'bundle','unbundle',$bundle) | Out-Null
        if (Test-LarpInputObjects $Inputs $SourceRoot) { Write-Host "Restored exact pinned objects from $bundle"; return }
        throw 'Restored bundle could not satisfy the complete object graph.'
    }
    Fetch-LarpExactInputObjects $Inputs $SourceRoot
    if (Test-LarpInputObjects $Inputs $SourceRoot) { Write-Host 'Recovered exact original objects by commit SHA.'; return }
    throw "Pinned Git history is unavailable and no complete backup exists at $bundle. Reference patches are preserved but cannot replace history-dependent merges safely. Do not skip integrations or synthesize ancestry."
}
function Restore-LarpInputRefs {
    param($Inputs,[string]$RepoRoot,[string]$SourceRoot)
    Restore-LarpInputObjects $Inputs $RepoRoot $SourceRoot
    foreach ($row in @(Get-LarpInputRefs $Inputs)) {
        Invoke-LarpBackupGit @('-C',$SourceRoot,'update-ref',$row.dest,$row.commit) | Out-Null
    }
}
