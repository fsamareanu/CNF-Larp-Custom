#Requires -Version 5.1

function Get-LarpConflictBlocks {
    param([AllowEmptyString()][string]$Text)
    # Ordinary two-sided Git markers. Reject incomplete, nested, or diff3 regions.
    $pattern = '(?ms)^<<<<<<<[^\r\n]*\r?\n(.*?)^=======[ \t]*\r?\n(.*?)^>>>>>>>[^\r\n]*(?:\r?\n|\z)'
    $blocks = [regex]::Matches($Text, $pattern)
    $markers = [regex]::Matches($Text, '(?m)^(?:<{7}|={7}|>{7}|\|{7})(?![<=>|])')
    if ($markers.Count -ne 3 * $blocks.Count) { return }
    foreach ($block in $blocks) { $block }
}

function Test-LarpReviewedStage2Evolution {
    param([string[]]$Expected, [string[]]$Actual)
    if (-not $Expected.Count -or $Expected.Count -ne $Actual.Count) { return $false }
    $pattern = '^100644 ([0-9a-f]{40}) ([123])\t(.+)$'
    for ($i = 0; $i -lt $Expected.Count; $i++) {
        $old = [regex]::Match($Expected[$i], $pattern)
        $new = [regex]::Match($Actual[$i], $pattern)
        if (-not ($old.Success -and $new.Success)) { return $false }
        if ($Expected[$i] -ceq $Actual[$i]) { continue }
        if ($old.Groups[2].Value -cne '2' -or $new.Groups[2].Value -cne '2' -or
            $old.Groups[3].Value -cne $new.Groups[3].Value) { return $false }
    }
    return $true
}

function Test-LarpAdditiveConflictPreimage {
    param([string]$Text, [string]$Reference)
    $blocks = @(Get-LarpConflictBlocks ($Text.Replace("`r`n", "`n")))
    $referenceLf = $Reference.Replace("`r`n", "`n")
    $pattern = '(?ms)^<<<<<<<[^\n]*\n(.*?)^\|{7}[^\n]*\n(.*?)^=======[ \t]*\n(.*?)^>>>>>>>[^\n]*(?:\n|\z)'
    $referenceBlocks = [regex]::Matches($referenceLf, $pattern)
    $markers = [regex]::Matches($referenceLf, '(?m)^(?:<{7}|={7}|>{7}|\|{7})(?![<=>|])')
    if ($blocks.Count -ne 1 -or $referenceBlocks.Count -ne 1 -or $markers.Count -ne 4) { return $false }
    $referenceBlock = $referenceBlocks[0]
    return ([string]::IsNullOrWhiteSpace($referenceBlock.Groups[2].Value) -and
        $blocks[0].Groups[1].Value -ceq $referenceBlock.Groups[1].Value -and
        $blocks[0].Groups[2].Value -ceq $referenceBlock.Groups[3].Value)
}

function Get-LarpGitMergeFileReference {
    param([string[]]$Stages, [switch]$Diff3)
    if ($Stages.Count -ne 3) { return }
    $files = @()
    try {
        foreach ($stage in $Stages) {
            $file = [IO.Path]::GetTempFileName()
            $files += $file
            [IO.File]::WriteAllText($file, $stage + "`n", [Text.UTF8Encoding]::new($false))
        }
        $options = @('-c', 'merge.conflictStyle=merge', 'merge-file', '--stdout')
        if ($Diff3) { $options += '--diff3' }
        $previous = $ErrorActionPreference
        try {
            $ErrorActionPreference = 'Continue'
            $lines = Invoke-LarpLoggedCommand git ($options + @($files[1], $files[0], $files[2])) -CaptureOutput
            $code = $LASTEXITCODE
        } finally { $ErrorActionPreference = $previous }
        if ($code -ge 1 -and $code -le 127) { return ($lines -join "`n") }
    } finally {
        foreach ($file in $files) { Remove-Item -LiteralPath $file -Force }
    }
}

function Merge-LarpRustModuleAdditions {
    param([string]$Text, [AllowEmptyString()][string]$Base, [string]$CurrentModule, [string]$IncomingModule, [string]$AfterModule)
    if ($CurrentModule -ceq $IncomingModule -or
        $CurrentModule -cnotmatch '^[A-Za-z_][A-Za-z0-9_]*$' -or
        $IncomingModule -cnotmatch '^[A-Za-z_][A-Za-z0-9_]*$') { return }
    $blocks = @(Get-LarpConflictBlocks $Text)
    if ($blocks.Count -ne 1) { return }
    $block = $blocks[0]
    $prefix = $Text.Substring(0, $block.Index)
    $anchor = '(?:\A|\n)[ \t]*mod[ \t]+' + [regex]::Escape($AfterModule) +
        '[ \t]*;[ \t]*(?://(?![/!])[^\r\n]*)?\r?\n(?:[ \t]*(?://(?![/!])[^\r\n]*)?\r?\n)*\z'
    # A shared attribute or doc comment would otherwise apply only to the first declaration.
    if ($prefix -cnotmatch $anchor) { return }
    $declaration = '[ \t]*pub[ \t]*\([ \t]*crate[ \t]*\)[ \t]+mod[ \t]+'
    for ($i = 1; $i -le 2; $i++) {
        $name = if ($i -eq 1) { $CurrentModule } else { $IncomingModule }
        $body = $block.Groups[$i].Value
        $declarations = @($body -split '\r?\n' | Where-Object {
            $_ -cnotmatch '^[ \t]*(?://(?![/!]).*)?$'
        })
        if ($declarations.Count -ne 1 -or $declarations[0] -cnotmatch ('^' + $declaration + $name + '[ \t]*;[ \t]*(?://(?![/!]).*)?$')) {
            return
        }
    }
    $outside = $Text.Remove($block.Index, $block.Length)
    # The reviewed declarations must actually be additions and must stay unique.
    $existing = '(?m)^[ \t]*(?:pub(?:[ \t]*\([^\r\n)]*\))?[ \t]+)?mod[ \t]+(?:r#)?(?:' +
        $CurrentModule + '|' + $IncomingModule + ')\b'
    if ($Base -cmatch $existing -or $outside -cmatch $existing) { return }
    # Keep the reviewed incoming-first order and the original spelling and comments.
    return $outside.Insert($block.Index, $block.Groups[2].Value + $block.Groups[1].Value)
}

function Join-LarpReviewedRustTests {
    param([string]$Text, [string]$PrefixPattern, [string]$SuffixPattern, [string]$Separator)
    # The caller attests to the reviewed conflict bodies and the test semantics.
    $blocks = @(Get-LarpConflictBlocks $Text)
    if ($blocks.Count -ne 1) { return }
    $block = $blocks[0]
    $prefix = $Text.Substring(0,$block.Index)
    $suffix = $Text.Substring($block.Index + $block.Length)
    if ($prefix -cnotmatch $PrefixPattern -or $suffix -cnotmatch $SuffixPattern) { return }
    return $prefix + $block.Groups[1].Value + $Separator + $block.Groups[2].Value + $suffix
}

function Invoke-LarpReviewedMergePort {
    param([string[]]$Expected, [string]$PatchPath)
    $actual = @(Invoke-Checked git @('ls-files', '--unmerged'))
    if (($actual -join "`n") -cne ($Expected -join "`n")) { return $false }
    $paths = @($Expected | ForEach-Object { ($_ -split "`t", 2)[1] } | Sort-Object -Unique)
    $patchFile = [IO.Path]::GetTempFileName()
    try {
        $patch = [IO.File]::ReadAllText($PatchPath).Replace("`r`n", "`n")
        [IO.File]::WriteAllText($patchFile, $patch, [Text.UTF8Encoding]::new($false))
        $patchPaths = @(Invoke-Checked git @('apply', '--numstat', '--', $patchFile) |
            ForEach-Object { ($_ -split "`t", 3)[2] } | Sort-Object -Unique)
        if (($paths -join "`n") -cne ($patchPaths -join "`n")) { throw 'Reviewed merge port does not match the conflict paths.' }
        # The port was generated against the reviewed stage-2 blobs and contains
        # the reconciled content of each conflicted file, including its clean hunks.
        Invoke-Checked git (@('restore', '--source=HEAD', '--staged', '--worktree', '--') + $paths) | Out-Host
        Invoke-Checked git @('apply', '--check', '--index', '--', $patchFile) | Out-Host
        Invoke-Checked git @('apply', '--index', '--', $patchFile) | Out-Host
        Assert-LarpMergeResolved
        return $true
    } finally {
        Remove-Item -LiteralPath $patchFile -Force
    }
}
