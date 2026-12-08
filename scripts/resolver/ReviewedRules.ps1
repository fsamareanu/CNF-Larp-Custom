#Requires -Version 5.1
# Reviewed resolutions: full stage triplets remain the strict fallback.
function Get-LarpResolutionRules {
    $resolutions = @{}
    foreach ($number in @(1558, 1534, 1074, 1049, 666, 1413, 763, 1552, 432, 1142, 1416, 1601)) {
        $resolutions[$number] = & (Join-Path $PSScriptRoot "../compatibility/larpcity/larp/compat-PR$number/compat-PR$number-reviewed.ps1")
    }
    return $resolutions
}

# Permit changes in the current stack (stage 2) only. Incoming and merge-base
# content, path set and modes must still match the reviewed rule. Check every
# patch against a temporary index before touching the real merge index.
function Test-LarpContextResolution {
    param([int]$PrNumber, [hashtable]$Rule, [string[]]$Expected, [string[]]$Actual)
    if ($PrNumber -notin @(1074, 1558, 1534, 1049, 1413, 763, 1552, 432) -or
        -not $Rule.Patch -or $Rule.UseIncoming -or $Expected.Count -ne $Actual.Count) { return $false }
    $paths = @()
    if (-not (Test-LarpReviewedStage2Evolution -Expected $Expected -Actual $Actual)) { return $false }
    $paths = @($Actual | ForEach-Object { ($_ -split "`t", 2)[1] } | Select-Object -Unique)
    $patch = $Rule.Patch.Replace("`r`n", "`n") + "`n"
    $patchPaths = @([regex]::Matches($patch, '(?m)^diff --git a/(.+?) b/(.+?)$') | ForEach-Object { $_.Groups[2].Value } | Where-Object { -not (Test-LarpDocumentationPath $_) } | Sort-Object -Unique)
    if ((($paths | Sort-Object) -join "`n") -cne ($patchPaths -join "`n")) { return $false }
    $tmp = Join-Path ([IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString())
    New-Item -ItemType Directory -Path $tmp | Out-Null
    $saved = $env:GIT_INDEX_FILE
    try {
        $index = Join-Path $tmp 'index'
        $patchFile = Join-Path $tmp 'reviewed.patch'
        [IO.File]::WriteAllText($patchFile, $patch, [Text.UTF8Encoding]::new($false))
        $env:GIT_INDEX_FILE = $index
        Invoke-Checked git @('read-tree', 'HEAD') | Out-Null
        # HEAD is stage 2. No checkout or modification of live index here.
        $excludes = @([regex]::Matches($patch, '(?m)^diff --git a/(.+?) b/(.+?)$') | ForEach-Object { $_.Groups[2].Value } | Where-Object { Test-LarpDocumentationPath $_ } | ForEach-Object { "--exclude=$_" })
        if (-not (Test-LarpGitApply -Arguments (@('apply','--cached','--check','--whitespace=nowarn') + $excludes + @($patchFile)))) { return $false }
        Invoke-Checked git (@('apply','--cached','--whitespace=nowarn') + $excludes + @($patchFile)) | Out-Null
        # Reject ambiguous preimages: each reviewed hunk must have a unique
        # exact preimage in the original stage-2 source, not merely a fuzzy fit.
        foreach ($section in @([regex]::Matches($patch, '(?ms)^diff --git a/(.+?) b/(.+?)\n.*?(?=^diff --git |\z)'))) {
            $path = $section.Groups[2].Value
            if (Test-LarpDocumentationPath $path) { continue }
            $source = ((Invoke-Checked git @('show', "HEAD:$path")) -join "`n") + "`n"
            foreach ($hunk in @([regex]::Matches($section.Value, '(?ms)^@@ [^\n]*\n(.*?)(?=^@@ |\z)'))) {
                $preimage = (($hunk.Groups[1].Value -split "`n") | Where-Object { $_.StartsWith(' ') -or $_.StartsWith('-') } | ForEach-Object { $_.Substring(1) }) -join "`n"
                if (-not $preimage) { return $false }
                $preimage += "`n"
                $at = $source.IndexOf($preimage, [StringComparison]::Ordinal)
                if ($at -lt 0 -or $at -ne $source.LastIndexOf($preimage, [StringComparison]::Ordinal)) { return $false }
            }
        }
        # Verify no new conflict markers or whitespace errors in the candidate.
        Invoke-Checked git @('diff','--cached','--check') | Out-Null
        return $true
    } finally {
        if ($null -eq $saved) { Remove-Item Env:GIT_INDEX_FILE -ErrorAction SilentlyContinue } else { $env:GIT_INDEX_FILE = $saved }
        Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
    }
}

function Assert-LarpMergeResolved {
    if (@(Invoke-Checked git @('ls-files','--unmerged')).Count -ne 0) { throw 'Unmerged index entries remain.' }
    Invoke-Checked git @('diff','--cached','--check') | Out-Host
}

# Match exact previously reviewed conflict bodies, not the entire stage-2 file.
# The known preimage must exist locally (e.g. from a previous build/snapshot).
# Never trust a cached resolution merely because Git found a similar conflict.
function Test-LarpReviewedConflictBodies {
    param([string[]]$Expected, [string[]]$Actual)
    if (-not (Test-LarpReviewedStage2Evolution -Expected $Expected -Actual $Actual)) { return $false }
    $paths = @($Actual | ForEach-Object { ($_ -split "`t",2)[1] } | Select-Object -Unique)
    foreach ($path in $paths) {
        $triplet = @($Expected | Where-Object { ($_ -split "`t",2)[1] -ceq $path })
        if ($triplet.Count -ne 3) { return $false }
        $blobs = @($triplet | ForEach-Object { ($_ -split ' ',3)[1] })
        $stages = @()
        foreach ($blob in $blobs) {
            if (-not (Test-LarpGitApply -Arguments @('cat-file','-e',$blob))) { return $false }
            $stages += ((Invoke-Checked git @('cat-file','blob',$blob)) -join "`n")
        }
        $reference = Get-LarpGitMergeFileReference -Stages $stages
        if (-not $reference) { return $false }
        $current = [IO.File]::ReadAllText($ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($path)).Replace("`r`n","`n")
        $oldBlocks = @(Get-LarpConflictBlocks $reference)
        $newBlocks = @(Get-LarpConflictBlocks $current)
        if ($oldBlocks.Count -ne $newBlocks.Count -or $oldBlocks.Count -eq 0) { return $false }
        for ($i = 0; $i -lt $oldBlocks.Count; $i++) {
            if ($oldBlocks[$i].Groups[1].Value -cne $newBlocks[$i].Groups[1].Value -or
                $oldBlocks[$i].Groups[2].Value -cne $newBlocks[$i].Groups[2].Value) { return $false }
        }
    }
    return $true
}
