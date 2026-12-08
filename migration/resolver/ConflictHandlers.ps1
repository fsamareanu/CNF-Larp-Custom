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

function Resolve-LarpNvidiaUserDataMerge {
    $hostPath = 'crates/larp-gpu/src/host.rs'
    $cachePath = 'crates/larp-gpu/src/shader_cache.rs'
    $emitPath = 'crates/larp-shader/src/emit/mod.rs'
    $lowerPath = 'crates/larp-shader/src/emit/lower.rs'
    $paths = @($hostPath, $cachePath, $emitPath)
    $conflicts = @(Invoke-Checked git @('diff', '--name-only', '--diff-filter=U'))
    if ($conflicts.Count -ne $paths.Count -or @($conflicts | Where-Object { $_ -cnotin $paths }).Count) { return $false }

    $files = @{}
    foreach ($path in ($paths + $lowerPath)) {
        $full = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($path)
        $files[$path] = [IO.File]::ReadAllText($full).Replace("`r`n", "`n")
    }
    $hostBlock = @(Get-LarpConflictBlocks $files[$hostPath])
    $cacheBlock = @(Get-LarpConflictBlocks $files[$cachePath])
    $emitBlock = @(Get-LarpConflictBlocks $files[$emitPath])
    if ($hostBlock.Count -ne 1 -or $cacheBlock.Count -ne 1 -or $emitBlock.Count -ne 1) { return $false }

    $hostOurs = $hostBlock[0].Groups[1].Value
    $hostIncoming = $hostBlock[0].Groups[2].Value
    if ($hostOurs -cnotmatch 'VendorId == 0x10de' -or $hostOurs -cnotmatch 'set_host_nvidia\(nvidia\)' -or
        $hostOurs -cnotmatch 'host_float_bits\(\)' -or $hostIncoming -cnotmatch 'VendorId == 0x10de' -or
        $hostIncoming -cnotmatch 'larp_shader::emit::set_host_nvidia\(') { return $false }
    $files[$hostPath] = $files[$hostPath].Replace($hostBlock[0].Value, $hostOurs)

    $cacheOurs = $cacheBlock[0].Groups[1].Value
    $cacheIncoming = $cacheBlock[0].Groups[2].Value
    if ($cacheOurs -cnotmatch 'hash\.update\(&larp_shader::emit::host_float_bits\(\)\.to_le_bytes\(\)\)' -or
        $cacheIncoming -cnotmatch 'hash\.update\(&\[u8::from\(larp_shader::emit::host_nvidia\(\)\)\]\)' -or
        $cacheOurs -cmatch 'emit::host_nvidia\(') { return $false }
    $files[$cachePath] = $files[$cachePath].Replace($cacheBlock[0].Value, ($cacheOurs + $cacheIncoming))

    $export = '^pub use lower::\{([a-z0-9_, ]+)\};$'
    $symbols = @(foreach ($side in 1, 2) {
        $row = [regex]::Match($emitBlock[0].Groups[$side].Value.Trim(), $export)
        if (-not $row.Success) { return $false }
        $row.Groups[1].Value -split ', '
    })
    if ('host_float_bits' -cnotin $symbols -or 'host_nvidia' -cnotin $symbols) { return $false }
    $exports = ($symbols | Sort-Object -CaseSensitive -Unique) -join ', '
    $files[$emitPath] = $files[$emitPath].Replace($emitBlock[0].Value, "pub use lower::{$exports};`n")

    $lower = $files[$lowerPath]
    $extraState = '/// Whether the host GPU is NVIDIA''s; see [`set_host_nvidia`].' + "`n" +
        'static HOST_NVIDIA: std::sync::atomic::AtomicBool = std::sync::atomic::AtomicBool::new(false);' + "`n`n"
    $extraSetter = @'
/// Whether the host GPU is NVIDIA's: its graphics stages add the host's zero to their
/// user-data rows (`super::shader::USER_ZERO` says why).
pub fn set_host_nvidia(nvidia: bool) {
    HOST_NVIDIA.store(nvidia, std::sync::atomic::Ordering::Relaxed);
}


'@
    $extraSetter = $extraSetter.Replace("`r`n", "`n")
    if ([regex]::Matches($lower, '(?m)^static HOST_NVIDIA:').Count -ne 2 -or
        [regex]::Matches($lower, '(?m)^pub fn set_host_nvidia\(').Count -ne 2 -or
        -not $lower.Contains($extraState) -or -not $lower.Contains($extraSetter) -or
        $lower -cnotmatch 'pub fn host_nvidia\(' -or $lower -cnotmatch 'fn user_zero_wanted\(') { return $false }
    $files[$lowerPath] = $lower.Replace($extraState, '').Replace($extraSetter, '')

    foreach ($path in $files.Keys) {
        $full = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($path)
        [IO.File]::WriteAllText($full, $files[$path], [Text.UTF8Encoding]::new($false))
    }
    Invoke-Checked git (@('add', '--') + $paths + $lowerPath) | Out-Host
    Write-Host 'Resolved #2811: use one NVIDIA capability and preserve both shader cache inputs.'
    return $true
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

function Merge-LarpManifestAndWriterBudget {
    param([string]$Source)
    $source = $Source.Replace("`r`n","`n")
    $blocks = @(Get-LarpConflictBlocks $source)
    if ($blocks.Count -ne 3) { return $null }
    $manifest, $recover, $tests = $blocks
    $kept = $manifest.Groups[1].Value
    $intent = $manifest.Groups[2].Value
    if ($kept -cnotmatch 'let warmed = warm_or_make\(' -or $kept -cnotmatch 'WORLD_LOAD|let world = !compute' -or
        $kept -cnotmatch 'let Some\(mut made\) = warmed else \{\n\z' -or
        $intent -cnotmatch 'self\.compile_or_skip_warmup\(\s*keep_resident,\s*super::blobs::budget_has_room,\s*host,' -or
        $recover.Groups[1].Value -cnotmatch 'if prefetch::release_failed\(self\)' -or
        $recover.Groups[2].Value.Trim().Length -ne 0) { return $null }
    if ($tests.Groups[1].Value -cnotmatch '^    fn boost_targets_only_a_worker' -or
        $tests.Groups[1].Value.TrimEnd() -cnotmatch 'assert_eq!\(parse_leave_out\(Some\(" , "\)\), \(Vec::new\(\), Vec::new\(\)\)\);\z' -or
        $tests.Groups[2].Value -cnotmatch '^    fn saturated_blob_budget_skips_blob_only_warmup_without_blocking_draw_requests\(') {
        return $null
    }

    $budgetPolicy = @'
        let mut warming = self.needs_blob_only(keep_resident);
        if warming && !budget_has_room() {
            if self.release_if_unasked(keep_resident) {
                return None;
            }
            warming = false;
        }
'@
    $budgetPolicy = $budgetPolicy.Replace("`r`n","`n")
    if ([regex]::Matches($source, [regex]::Escape($budgetPolicy)).Count -ne 1) { return $null }
    $warming = '        let warming = self.needs_blob_only(keep_resident);'
    if ([regex]::Matches($kept,[regex]::Escape($warming)).Count -ne 1 ) { return $null }
    $gate = @'
        let Some(warming) = self.warming_with_budget(keep_resident, super::blobs::budget_has_room) else {
            let (lock, done) = &DONE;
            let _held = lock.lock().unwrap_or_else(|e| e.into_inner());
            done.notify_all();
            return;
        };
'@
    $retainedTests = $tests.Groups[1].Value + "    }`n`n    #[test]`n" + $tests.Groups[2].Value
    $fixed = $source.Remove($tests.Index,$tests.Length).Insert($tests.Index,$retainedTests)
    $fixed = $fixed.Remove($recover.Index,$recover.Length).Insert($recover.Index,$recover.Groups[1].Value)
    $fixed = $fixed.Remove($manifest.Index,$manifest.Length).Insert($manifest.Index,$kept.Replace($warming,$gate.Replace("`r`n","`n")))

    $fixed = $fixed.Replace($budgetPolicy,'        let warming = self.warming_with_budget(keep_resident, budget_has_room)?;')
    $helper = @'
    fn warming_with_budget(
        &self,
        keep_resident: bool,
        budget_has_room: impl FnOnce() -> bool,
    ) -> Option<bool> {
PLACEHOLDER
        Some(warming)
    }

    #[cfg(test)]
    fn compile_or_skip_warmup<T>(
'@
    $helper = $helper.Replace("`r`n","`n").Replace('PLACEHOLDER',$budgetPolicy)
    $declaration = '    fn compile_or_skip_warmup<T>('
    if ([regex]::Matches($fixed,[regex]::Escape($declaration)).Count -ne 1) { return $null }
    $fixed.Replace($declaration,$helper)
}

function Merge-LarpRetirementBuckets {
    param([string]$Text, [string]$Current)
    $Text = $Text.Replace("`r`n", "`n")
    $Current = $Current.Replace("`r`n", "`n")
    $blocks = @(Get-LarpConflictBlocks $Text)
    if ($blocks.Count -ne 6 -or $Text -cnotmatch 'retired_contiguous' -or
        $blocks[0].Groups[2].Value -cnotmatch 'BTreeMap<u64, Vec<Retired>>' -or
        $blocks[1].Groups[2].Value -cnotmatch '\.entry\(started\)' -or
        $blocks[2].Groups[2].Value -cnotmatch '\.entry\(started\)' -or
        $blocks[3].Groups[2].Value -cnotmatch 'split_off\(&\(finished \+ 1\)\)' -or
        $blocks[4].Groups[2].Value -cnotmatch 'split_off\(&\(finished \+ 1\)\)' -or
        $blocks[5].Groups[2].Value -cnotmatch 'RETIRED_WAITING\.load') { return $null }
    for ($i = $blocks.Count - 1; $i -ge 0; --$i) {
        $block = $blocks[$i]
        $Text = $Text.Remove($block.Index,$block.Length).Insert($block.Index,$block.Groups[1].Value)
    }
    $original = [regex]::Match($Current,'(?ms)^fn bury\(finished: u64\) \{.*?(?=^/// Immediately offloads)')
    $bury = [regex]::Match($Text,'(?ms)^fn bury\(finished: u64\) \{.*?(?=^/// Immediately offloads)')
    $reap = [regex]::Match($Current,'(?ms)^pub\(crate\) fn reap_now<.*?(?=^/// Objects )')
    $seenReap = [regex]::Match($Text,'(?ms)^pub\(crate\) fn reap_now<.*?(?=^/// Objects )')
    if (!$original.Success -or !$bury.Success -or !$reap.Success -or !$seenReap.Success) { return $null }
    $tail = $original.Value.IndexOf('    if release_done.is_empty()')
    if ($tail -lt 0) { return $null }
    $newBury = @'
fn take_retirement_buckets<T>(
    retired: &mut std::collections::BTreeMap<u64, Vec<T>>,
    finished: u64,
) -> std::collections::BTreeMap<u64, Vec<T>> {
    let kept = finished.checked_add(1).map_or_else(std::collections::BTreeMap::new, |next| retired.split_off(&next));
    let done = std::mem::replace(retired, kept);
    RETIRED_QUEUED.fetch_sub(done.values().map(Vec::len).sum(), Ordering::SeqCst);
    done
}

fn bury(finished: u64) {
    let done = {
        let mut retired = RETIRED.lock().unwrap_or_else(|e| e.into_inner());
        take_retirement_buckets(&mut retired, finished)
    };
    drop(done);
    let release_done: Vec<ReleaseEntry> = {
        let mut retired = RETIRED_RELEASE.lock().unwrap_or_else(|e| e.into_inner());
        take_retirement_buckets(&mut retired, finished).into_values().flatten().collect()
    };
'@
    $Text = $Text.Replace($bury.Value,$newBury.Replace("`r`n","`n") + "`n" + $original.Value.Substring($tail)).Replace($seenReap.Value,$reap.Value)
    $pairs = [ordered]@{
        'static RETIRED: Mutex<Vec<(u64, Retired)>> = Mutex::new(Vec::new());' = 'static RETIRED: Mutex<std::collections::BTreeMap<u64, Vec<Retired>>> = Mutex::new(std::collections::BTreeMap::new());'
        'retired.extend(ready_retired.into_iter().map(|obj| (stamp, obj)));' = 'retired.entry(stamp).or_default().extend(ready_retired);'
        'retired.extend(ready_release.into_iter().map(|(_, bytes, obj)| (stamp, bytes, obj)));' = 'retired.entry(stamp).or_default().extend(ready_release.into_iter().map(|(_, bytes, obj)| (stamp, bytes, obj)));'
        'retired.push((started, Retired(Box::new(object))));' = 'retired.entry(started).or_default().push(Retired(Box::new(object)));'
        'retired.push((started, bytes, Box::new(object)));' = 'retired.entry(started).or_default().push((started, bytes, Box::new(object)));'
        'RETIRED.lock().unwrap_or_else(|e| e.into_inner()).len();' = 'RETIRED.lock().unwrap_or_else(|e| e.into_inner()).values().map(Vec::len).sum::<usize>();'
        'RETIRED_RELEASE.lock().unwrap_or_else(|e| e.into_inner()).len();' = 'RETIRED_RELEASE.lock().unwrap_or_else(|e| e.into_inner()).values().map(Vec::len).sum::<usize>();'
    }
    foreach ($key in $pairs.Keys) {
        if ([regex]::Matches($Text,[regex]::Escape($key)).Count -ne 1) { return $null }
        $Text = $Text.Replace($key,$pairs[$key])
    }
    $type = [regex]::Matches($Text,'(?ms)^type ReleaseEntry = [^\n]+\n(?:(?://[^\n]*|\n)\n)*static RETIRED_RELEASE: Mutex<[^\n]+\n(?:[ \t]+Mutex::new[^\n]+\n)?')
    if ($type.Count -ne 1) { return $null }
    $decl = @'
type ReleaseEntry = (u64, usize, Box<dyn std::any::Any + Send>);
static RETIRED_RELEASE: Mutex<std::collections::BTreeMap<u64, Vec<ReleaseEntry>>> =
    Mutex::new(std::collections::BTreeMap::new());
'@
    $Text.Replace($type[0].Value,$decl.Replace("`r`n","`n")+"`n")
}

function Set-LarpUniqueText {
    param([string]$Text, [string]$Before, [string]$After)
    if ([regex]::Matches($Text,[regex]::Escape($Before)).Count -ne 1) {
        throw "Expected exactly one source anchor: $Before"
    }
    $Text.Replace($Before,$After)
}

function Merge-LarpAsyncRegistration {
    param([string]$Source)
    # Register pending queue work before publication. The worker drops this
    # token outside the queue lock only after Host submission (including its
    # own STARTED publication) or an abort. Pending retirements then have
    # the same synchronization contract as inline submitters.
    $Source = Set-LarpUniqueText $Source 'VecDeque<(u64, bool, QueueOp)>' 'VecDeque<(u64, Option<crate::host::ActiveGuard>, QueueOp)>'
    $Source = Set-LarpUniqueText $Source '    ensure_async_worker();' "    ensure_async_worker();`n    let registration = tracks_work.then(crate::host::enter_submit_guard);"
    $Source = Set-LarpUniqueText $Source 'st.ops.push_back((seq, tracks_work, op));' 'st.ops.push_back((seq, registration, op));'
    $Source = Set-LarpUniqueText $Source 'let (seq, tracks_work, op) =' 'let (seq, registration, op) ='
    $drop = @'
        if let Some(registration) = registration {
            drop(registration);
            ASYNC_PENDING_WORK.fetch_sub(1, Ordering::AcqRel);
        }
'@
    $old = @'
        if tracks_work {
            ASYNC_PENDING_WORK.fetch_sub(1, Ordering::AcqRel);
        }
'@
    Set-LarpUniqueText $Source $old.Replace("`r`n","`n") $drop.Replace("`r`n","`n")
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

function Merge-LarpPlacedHeapSizing {
    param([string]$Source)
    $text = $Source -replace '\r\n', "`n"
    $blocks = @(Get-LarpConflictBlocks $text)
    if ($blocks.Count -ne 3) { return $null }
    $start,$making,$tests = $blocks
    if ($start.Groups[1].Value -cnotmatch '^\s*if ahead_mode\(\) == 2 \{\n\s*ahead_start\(\);\s*\z' -or
        $start.Groups[2].Value -cnotmatch '^\s*if !kind\.holds\(len\) \{\n\s*return None;\s*\z' -or
        $making.Groups[1].Value -cnotmatch 'let _making = if ahead_mode\(\) == 2' -or
        $making.Groups[2].Value -cnotmatch 'let capacity = kind\.heap_size\(\);' -or
        $tests.Groups[1].Value -cnotmatch 'fn ahead_make\(kind: Kind\)' -or
        $tests.Groups[2].Value -cnotmatch 'fn occupancy_counts_present_heaps_only\(') { return $null }

    $text = $text.Replace($start.Value,($start.Groups[2].Value + '    }' + "`n" + $start.Groups[1].Value))
    $text = $text.Replace($making.Value,$making.Groups[1].Value)
    $text = $text.Replace($tests.Value,($tests.Groups[1].Value + "`n" + $tests.Groups[2].Value))

    $edits = [ordered]@{
        '    if ahead_mode() == 2 {#LF#        CUT[kind as usize].fetch_add(len, Ordering::Relaxed);' = '    let capacity = kind.heap_size();#LF#    if ahead_mode() == 2 {#LF#        CUT[kind as usize].fetch_add(len, Ordering::Relaxed);'
        '/// The description of a heap of #T#kind#T# (all [#T#HEAP#T#] long).' = '/// The description of a heap of #T#kind#T#, sized for its backing pool.'
        '        SizeInBytes: HEAP,' = '        SizeInBytes: kind.heap_size(),'
        '    pool.heaps.iter().flatten().count() as u64 * HEAP' = '    pool.heaps.iter().flatten().map(|heap| heap.capacity).sum()'
        '    (rate * LEAD_MS / 1000).clamp(AHEAD_LOW, 2 * HEAP)' = '    let capacity = kind.heap_size();#LF#    (rate * LEAD_MS / 1000).clamp(AHEAD_LOW.min(capacity), 2 * capacity)'
        '    if twice || RATE[kind].load(Ordering::Relaxed) * LEAD_MS / 1000 > HEAP { 2 } else { 1 }' = '    let capacity = [Kind::Card, Kind::Upload, Kind::ReadBack, Kind::Shared][kind].heap_size();#LF#    if twice || RATE[kind].load(Ordering::Relaxed) * LEAD_MS / 1000 > capacity { 2 } else { 1 }'
        '    crate::made::at("heap of placed buffers", HEAP);#LF#    crate::hostmem::heap_of_pieces(kind.place(), HEAP);' = '    let capacity = kind.heap_size();#LF#    crate::made::at("heap of placed buffers", capacity);#LF#    crate::hostmem::heap_of_pieces(kind.place(), capacity);'
        '    free.insert(0, HEAP);#LF#    LAST_AHEAD.lock().unwrap_or_else(|e| e.into_inner())[kind as usize]' = '    free.insert(0, capacity);#LF#    LAST_AHEAD.lock().unwrap_or_else(|e| e.into_inner())[kind as usize]'
        '    let made = Heap { heap, free, free_bytes: HEAP };#LF#    let mut pools = pools();' = '    let made = Heap { heap, capacity, free, free_bytes: capacity };#LF#    let mut pools = pools();'
        '        let made = Heap { heap, free, free_bytes: HEAP };' = '        let made = Heap { heap, capacity: HEAP, free, free_bytes: HEAP };'
        '"LARP_HEAP_AHEAD={}: makes of {} MiB heaps of placed buffers counted by kind and thread{}",#LF#                if m == 1 { "report" } else { "1" },#LF#                HEAP >> 20,' = '"LARP_HEAP_AHEAD={}: placed buffer heap creation counted by kind and thread{}",#LF#                if m == 1 { "report" } else { "1" },'
        '"heap ahead (LARP_HEAP_AHEAD={}) {}: heaps of {} MiB {}; longest on demand {:.3} ms; upload heaps stocked at start {} ({:.1} ms), kept while held is at most {} MB",#LF#        if ahead_mode() == 2 { "1" } else { "report" },#LF#        if exit { "at exit, the whole run" } else { "the last 5 s" },#LF#        HEAP >> 20,' = '"heap ahead (LARP_HEAP_AHEAD={}) {}: {}; longest on demand {:.3} ms; upload heaps stocked at start {} ({:.1} ms), kept while held is at most {} MB",#LF#        if ahead_mode() == 2 { "1" } else { "report" },#LF#        if exit { "at exit, the whole run" } else { "the last 5 s" },'
    }
    foreach ($edit in $edits.GetEnumerator()) {
        $old = $edit.Key.Replace('#LF#',[string][char]10).Replace('#T#',[string][char]96)
        $new = $edit.Value.Replace('#LF#',[string][char]10).Replace('#T#',[string][char]96)
        if ([regex]::Matches($text,[regex]::Escape($old)).Count -ne 1) { return $null }
        $text = $text.Replace($old,$new)
    }
    $text
}

# Fail closed if the shared warm manifest loses the NVIDIA translation identity.
function Assert-LarpNvidiaManifestIdentity {
    param([string]$Source)
    $source = $Source.Replace("`r`n","`n")
    $body = [regex]::Match($source, '(?ms)^fn translation_settings\(\) -> \[u8; 32\] \{\n(.*?)^\}')
    if (-not $body.Success -or [regex]::Matches($body.Groups[1].Value, 'hash\.update\(&\[u8::from\(larp_shader::emit::host_nvidia\(\)\)\]\);').Count -ne 1) {
        throw 'Shared #2811/#2843 manifest lost or duplicated NVIDIA translation identity; reconcile before building.'
    }
}
