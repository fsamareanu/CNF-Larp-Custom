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
    param([string]$Text, [AllowEmptyString()][string]$Base, [string]$CurrentModule, [string]$IncomingModule, [string]$AfterModule, [string]$AdditionalPrivateModule)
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
        if ($i -eq 1 -and $AdditionalPrivateModule -and $declarations.Count -eq 2) {
            $privatePattern = '^[ 	]*mod[ 	]+' + [regex]::Escape($AdditionalPrivateModule) + '[ 	]*;[ 	]*(?://(?![/!]).*)?$'
            $private = @($declarations | Where-Object { $_ -cmatch $privatePattern })
            if ($private.Count -ne 1) { return }
            $privateInBase = '(?m)^[ 	]*(?:pub(?:[ 	]*\([^\r\n)]*\))?[ 	]+)?mod[ 	]+' + [regex]::Escape($AdditionalPrivateModule) + '\b'
            if ($Base -cmatch $privateInBase -or $Text.Remove($block.Index,$block.Length) -cmatch $privateInBase) { return }
            $declarations = @($declarations | Where-Object { $_ -cnotmatch $privatePattern })
        }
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

function Merge-LarpShaderReplacementPolicies {
    param([string]$Source)
    $text = $Source.Replace("`r`n", "`n")
    $b = @(Get-LarpConflictBlocks $text)
    if ($b.Count -ne 5) { return $null }
    $parts = @(for ($i = 0; $i -lt $b.Count - 1; $i++) {
        $start = $b[$i].Index + $b[$i].Length
        $text.Substring($start, $b[$i + 1].Index - $start)
    })
    $tail = $text.Substring($b[4].Index + $b[4].Length)
    if ($b[0].Groups[1].Value -cnotmatch 'enum B8f3f797ReplacePolicy\b[\s\S]*fn b8f3f797_replace_policy\(\n\z' -or
        $b[0].Groups[2].Value -cnotmatch 'enum VoxelFoliagePolicy\b[\s\S]*fn voxel_foliage_policy\(\n\z' -or
        $parts[0] -cnotmatch '^    hash: &str,\n    stage: &str,\n    env_override: Option<&str>,\n    is_discrete_nvidia: bool,\n\z' -or
        $b[1].Groups[1].Value -cnotmatch '\) -> B8f3f797ReplacePolicy \{' -or
        $b[1].Groups[2].Value -cnotmatch '\) -> VoxelFoliagePolicy \{' -or
        $b[2].Groups[1].Value -cnotmatch '^    } else if stage == "compute" && hash == "b8f3f7979d6bbc50"' -or
        $b[2].Groups[2].Value -cnotmatch '^    } else if stage == "pixel" && VOXEL_FOLIAGE_PIXEL_HASHES' -or
        $b[3].Groups[1].Value.Trim() -cne 'use super::{B8f3f797ReplacePolicy, NvidiaShadowPolicy, b8f3f797_replace_policy, nvidia_shadow_policy};' -or
        $b[3].Groups[2].Value.Trim() -cne 'use super::{NvidiaShadowPolicy, VoxelFoliagePolicy, nvidia_shadow_policy, voxel_foliage_policy};' -or
        $b[4].Groups[1].Value -cnotmatch 'fn b8f3f797_replace_policy_gates_to_verified_wave32_nvidia_by_default\(' -or
        $b[4].Groups[2].Value -cnotmatch '^    fn voxel_foliage_policy_gates_to_discrete_nvidia_with_env_overrides\(' -or
        $parts[3] -cnotmatch '#\[test\]\s*\z' -or $tail -cnotmatch '^    }\n}\n') { return $null }
    $functionEnd = "    }`n}`n"
    $branchEnd = "                );`n                return None;`n            }`n        }`n"
    if (-not $parts[1].StartsWith($functionEnd) -or -not $parts[2].StartsWith($branchEnd)) { return $null }
    $policies = $b[0].Groups[1].Value + $parts[0] + $b[1].Groups[1].Value + $functionEnd + "`n" +
        $b[0].Groups[2].Value + $parts[0] + $b[1].Groups[2].Value
    $branches = $b[2].Groups[1].Value + $branchEnd + $b[2].Groups[2].Value
    return $text.Substring(0, $b[0].Index) + $policies + $parts[1] + $branches + $parts[2] +
        "    use super::{B8f3f797ReplacePolicy, NvidiaShadowPolicy, VoxelFoliagePolicy, b8f3f797_replace_policy, nvidia_shadow_policy, voxel_foliage_policy};`n" +
        $parts[3] + $b[4].Groups[1].Value + "    }`n`n    #[test]`n" + $b[4].Groups[2].Value + $tail
}

function Invoke-LarpReviewedMergePort {
    param([string[]]$Expected, [string]$PatchPath, [switch]$ThreeWay)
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
        $applyMode = if ($ThreeWay) { '--3way' } else { '--index' }
        Invoke-Checked git @('apply', '--check', $applyMode, '--', $patchFile) | Out-Host
        Invoke-Checked git @('apply', $applyMode, '--', $patchFile) | Out-Host
        Assert-LarpMergeResolved
        return $true
    } finally {
        Remove-Item -LiteralPath $patchFile -Force
    }
}

function Merge-LarpWorkerPriorityConflict {
    param([string]$Source)
    $source = $Source.Replace("`r`n", "`n")
    $blocks = @(Get-LarpConflictBlocks $source)
    if ($blocks.Count -ne 1) { return $null }
    $block = $blocks[0]
    $kept = $block.Groups[1].Value
    $incoming = $block.Groups[2].Value
    if ($kept -cnotmatch 'raised = set_own_priority\(lock, mark, raised, want' -or
        $incoming -cnotmatch 'else if pipelines_lowest\(\) \{\s*THREAD_PRIORITY_LOWEST' -or
        $source -cnotmatch 'raised = after_made\(lock, mark, raised\);' -or
        $source -cnotmatch 'fn pipelines_lowest\(\) -> bool') { return $null }
    $old = '    let priority = if normal { THREAD_PRIORITY_NORMAL } else { THREAD_PRIORITY_BELOW_NORMAL };'
    if ([regex]::Matches($source, [regex]::Escape($old)).Count -ne 1) { return $null }
    $replacement = @'
    let priority = if normal {
        THREAD_PRIORITY_NORMAL
    } else if pipelines_lowest() {
        windows_sys::Win32::System::Threading::THREAD_PRIORITY_LOWEST
    } else {
        THREAD_PRIORITY_BELOW_NORMAL
    };
'@
    $source.Remove($block.Index,$block.Length).Insert($block.Index,$kept).Replace($old,$replacement.Replace("`r`n","`n"))
}

# Both sides added string entries and Git merged the array body. Validate the
# complete body and derive the Rust type length from the retained entries.
function Merge-LarpRustStringArrayHeader {
    param([string]$Source, [string]$Name)
    $code = $Source.Replace([string][char]13 + [char]10, [string][char]10)
    $blocks = @(Get-LarpConflictBlocks $code)
    if ($blocks.Count -ne 1) { return $null }
    $block = $blocks[0]
    $header = '(?m)\A(?<comment>(?:/// [^\n]+\n)*)const ' + [regex]::Escape($Name) +
        ': \[&str; [0-9]+\] = \[\n\z'
    if ($block.Groups[1].Value -cnotmatch $header -or $block.Groups[2].Value -cnotmatch $header) { return $null }
    $selected = [regex]::Match($block.Groups[2].Value, $header)
    $body = [regex]::Match($code.Substring($block.Index + $block.Length), '\A(?<entries>(?:[ \t]+"[A-Z][A-Z0-9_]+",\n)+)\];')
    if (-not $body.Success) { return $null }
    $names = @([regex]::Matches($body.Groups['entries'].Value, '"([^"]+)"') | ForEach-Object { $_.Groups[1].Value })
    if (@($names | Select-Object -Unique).Count -ne $names.Count) { return $null }
    $newHeader = $selected.Groups['comment'].Value + ('const {0}: [&str; {1}] = [' -f $Name, $names.Count) + [char]10
    $code.Remove($block.Index,$block.Length).Insert($block.Index,$newHeader)
}

function Set-LarpUniqueText {
    param([string]$Text, [string]$Before, [string]$After)
    if ([regex]::Matches($Text,[regex]::Escape($Before)).Count -ne 1) {
        throw "Expected exactly one source anchor: $Before"
    }
    $Text.Replace($Before,$After)
}

function Set-LarpNative16Default {
    # Preserve activation after a positive device probe and keep offline opt-in.
    foreach ($path in @('crates/larp-gpu/src/host.rs', 'apps/larp/src/translate.rs')) {
        $full = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($path)
        $raw = [IO.File]::ReadAllText($full)
        $source = $raw.Replace("`r`n", "`n")
        if ($path.EndsWith('/host.rs')) {
            $source = Set-LarpUniqueText $source '(Some(true), Some(true)) => (true, false),' '(Some(true), None | Some(true)) => (true, false),'
            $source = Set-LarpUniqueText $source 'resolve_host_native16(Some(true), None), (false, false)' 'resolve_host_native16(Some(true), None), (true, false)'
            $old = "            (false, false)`n        );`n        assert!(!larp_shader::emit::host_native16());`n`n        // " + '`=1`'
            $new = "            (true, false)`n        );`n        assert!(larp_shader::emit::host_native16());`n`n        // " + '`=1`'
            $source = Set-LarpUniqueText $source $old $new
            $source = Set-LarpUniqueText $source 'Unset on a probed-supported host stays off by default.' 'Unset on a probed-supported host enables native FP16.'
            $source = Set-LarpUniqueText $source 'apply_host_native16_is_opt_in_and_never_overrides_negative_probe' 'apply_host_native16_defaults_to_probe_and_never_overrides_negative_probe'
            $old = '/// Native 16-bit shader ops are off (`false`) by default everywhere when' + "`n" + '/// `LARP_HOST_NATIVE16` is unset or `0`. `LARP_HOST_NATIVE16=1` opts in when a'
            $source = Set-LarpUniqueText $source $old ('/// A positive device probe enables native 16-bit shader ops unless' + "`n" + '/// `LARP_HOST_NATIVE16=0`. `LARP_HOST_NATIVE16=1` also enables them when a')
            $source = Set-LarpUniqueText $source 'host device: native 16-bit shader ops (opt-in via LARP_HOST_NATIVE16=1)' 'host device: native 16-bit shader ops'
        } else {
            $source = Set-LarpUniqueText $source 'if env_override != Some(true) {' 'if env_override == Some(false) {'
            $source = Set-LarpUniqueText $source '} else if !larp_shader::emit::host_native16() {' '} else if env_override == Some(true) && !larp_shader::emit::host_native16() {'
            $old = '    // Native 16-bit shader lowering is opt-in via `LARP_HOST_NATIVE16=1` (off' + "`n" + '    // by default everywhere) and never overrides a negative `--pipelines` or' + "`n" + '    // runtime `OPTIONS4` host probe.'
            $source = Set-LarpUniqueText $source $old ('    // Preserve a positive device probe. Offline translation requires explicit opt-in.')
            $old = '        // Unset (`None`) stays `false` for both `pipelines=true` (even on a' + "`n" + '        // probed-supported host) and `pipelines=false` offline.'
            $source = Set-LarpUniqueText $source $old '        // An unset override keeps the positive host probe and disables offline FP16.'
            $old = '        assert_eq!(env, None);' + "`n" + '        larp_gpu::host::apply_host_native16(Some(true), env);' + "`n" + '        configure_native16(true, env);' + "`n" + '        assert!(!larp_shader::emit::host_native16());' + "`n`n" + '        larp_shader::emit::set_host_native16(true);'
            $new = $old.Replace('assert!(!larp_shader', 'assert!(larp_shader').Replace('larp_shader::emit::set_host_native16(true);', 'larp_gpu::host::apply_host_native16(Some(false), env);')
            $source = Set-LarpUniqueText $source $old $new
        }
        if ($raw.Contains("`r`n")) { $source = $source.Replace("`n", "`r`n") }
        [IO.File]::WriteAllText($full, $source, [Text.UTF8Encoding]::new($false))
        Invoke-Checked git @('add', '--', $path) | Out-Host
    }
}

# Fail closed if the shared warm manifest loses the NVIDIA translation identity.
function Assert-LarpNvidiaManifestIdentity {
    param([string]$Source)
    $source = $Source.Replace("`r`n","`n")
    $body = [regex]::Match($source, '(?ms)^fn translation_settings\(\) -> \[u8; 32\] \{\n(.*?)^\}')
    if ($body.Success -and $body.Groups[1].Value.Trim() -ceq 'translation_settings_with(larp_shader::emit::host_native16())') {
        $body = [regex]::Match($source, '(?ms)^fn translation_settings_with\(native16: bool\) -> \[u8; 32\] \{\n(.*?)^\}')
        if (-not $body.Success -or [regex]::Matches($body.Groups[1].Value,'hash\.update\(&\[u8::from\(native16\)\]\);').Count -ne 1) {
            throw 'Shared manifest lost or duplicated the native FP16 setting.'
        }
    }
    if (-not $body.Success -or [regex]::Matches($body.Groups[1].Value, 'hash\.update\(&\[u8::from\(larp_shader::emit::host_nvidia\(\)\)\]\);').Count -ne 1) {
        throw 'Shared #2811/#2843 manifest lost or duplicated NVIDIA translation identity; reconcile before building.'
    }
}
