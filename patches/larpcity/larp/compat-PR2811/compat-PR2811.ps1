function Resolve-LarpNvidiaUserDataMerge {
    $hostPath = 'crates/larp-gpu/src/host.rs'
    $cachePath = 'crates/larp-gpu/src/shader_cache.rs'
    $emitPath = 'crates/larp-shader/src/emit/mod.rs'
    $lowerPath = 'crates/larp-shader/src/emit/lower.rs'
    $bitcodePath = 'crates/larp-shader/src/emit/bitcode.rs'
    $manifestPath = 'crates/larp-gpu/src/pipeline/manifest.rs'
    $conflicts = @(Invoke-Checked git @('diff', '--name-only', '--diff-filter=U'))
    $hasBitcodeConflict = $bitcodePath -cin $conflicts
    $hasManifestConflict = $manifestPath -cin $conflicts
    $paths = if ($hasBitcodeConflict) { @($bitcodePath, $cachePath, $emitPath) }
             elseif ($hasManifestConflict) { @($manifestPath, $cachePath, $emitPath) }
             else { @($hostPath, $cachePath, $emitPath) }
    if ($conflicts.Count -ne $paths.Count -or @($conflicts | Where-Object { $_ -cnotin $paths }).Count) { return $false }

    $files = @{}
    foreach ($path in ($paths + $lowerPath)) {
        $full = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($path)
        $files[$path] = [IO.File]::ReadAllText($full).Replace("`r`n", "`n")
    }
    $cacheBlock = @(Get-LarpConflictBlocks $files[$cachePath])
    $emitBlock = @(Get-LarpConflictBlocks $files[$emitPath])
    if ($cacheBlock.Count -ne 1 -or $emitBlock.Count -ne 1) { return $false }
    if ($hasBitcodeConflict) {
        $bitcodeBlock = @(Get-LarpConflictBlocks $files[$bitcodePath])
        if ($bitcodeBlock.Count -ne 1) { return $false }
        $block = $bitcodeBlock[0]
        $ours = $block.Groups[1].Value
        $incoming = $block.Groups[2].Value
        if ($ours -cnotmatch 'pub fn half_nonzero_k\(' -or $ours.TrimEnd() -cnotmatch '(?m)^        \}\z' -or
            $incoming -cnotmatch '#\[cfg\(test\)\]\n    pub\(super\) fn cbuffer_rows\(' -or
            $incoming.TrimEnd() -cnotmatch '\}\)\.collect\(\)\z' -or
            $files[$bitcodePath].Substring($block.Index + $block.Length) -cnotmatch '^    \}\n') { return $false }
        $files[$bitcodePath] = $files[$bitcodePath].Replace($block.Value, ($ours + "    }`n`n" + $incoming))
    } elseif ($hasManifestConflict) {
        $blocks = @(Get-LarpConflictBlocks $files[$manifestPath])
        if ($blocks.Count -ne 2 -or
            $blocks[0].Groups[1].Value -cnotmatch 'host_native16' -or
            $blocks[0].Groups[2].Value -cnotmatch 'host_nvidia' -or
            $blocks[1].Groups[1].Value.Trim() -cne 'hash.update(&[u8::from(native16)]);' -or
            $blocks[1].Groups[2].Value.Trim() -cne 'hash.update(&[u8::from(larp_shader::emit::host_nvidia())]);') { return $false }
        $comment = '/// (host_uses_wave32), native FP16 (host_native16), NVIDIA (host_nvidia),' + "`n/// every switch a translation reads`n"
        $files[$manifestPath] = $files[$manifestPath].Replace($blocks[0].Value,$comment).
            Replace($blocks[1].Value, ($blocks[1].Groups[1].Value + $blocks[1].Groups[2].Value))
    } else {
        $hostBlock = @(Get-LarpConflictBlocks $files[$hostPath])
        if ($hostBlock.Count -ne 1) { return $false }
        $hostOurs = $hostBlock[0].Groups[1].Value
        $hostIncoming = $hostBlock[0].Groups[2].Value
        if ($hostOurs -cnotmatch 'VendorId == 0x10de' -or $hostOurs -cnotmatch 'set_host_nvidia\(nvidia\)' -or
            $hostOurs -cnotmatch 'host_float_bits\(\)' -or $hostIncoming -cnotmatch 'VendorId == 0x10de' -or
            $hostIncoming -cnotmatch 'larp_shader::emit::set_host_nvidia\(') { return $false }
        $files[$hostPath] = $files[$hostPath].Replace($hostBlock[0].Value, $hostOurs)
    }

    $cacheOurs = $cacheBlock[0].Groups[1].Value
    $cacheIncoming = $cacheBlock[0].Groups[2].Value
    $hasFloatIdentity = $cacheOurs -cmatch 'hash\.update\(&larp_shader::emit::host_float_bits\(\)\.to_le_bytes\(\)\)'
    $hasNativeIdentity = $cacheOurs -cmatch 'emit::pin_droppable\(' -and $cacheOurs -cmatch 'emit::host_native16\('
    if ((-not $hasFloatIdentity -and -not (($hasBitcodeConflict -or $hasManifestConflict) -and $hasNativeIdentity)) -or
        $cacheIncoming -cnotmatch 'hash\.update\(&\[u8::from\(larp_shader::emit::host_nvidia\(\)\)\]\)' -or
        $cacheOurs -cmatch 'emit::host_nvidia\(') { return $false }
    $files[$cachePath] = $files[$cachePath].Replace($cacheBlock[0].Value, ($cacheOurs + $cacheIncoming))

    $export = '^pub use lower::\{\s*([a-z0-9_, \n]+?)\s*\};$'
    $symbols = @(foreach ($side in 1, 2) {
        $row = [regex]::Match($emitBlock[0].Groups[$side].Value.Trim(), $export)
        if (-not $row.Success) { return $false }
        $row.Groups[1].Value -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ }
    })
    if (($hasFloatIdentity -and 'host_float_bits' -cnotin $symbols) -or 'host_nvidia' -cnotin $symbols) { return $false }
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
    if (($hasBitcodeConflict -or $hasManifestConflict) -and [regex]::Matches($lower,'(?m)^static HOST_NVIDIA:').Count -eq 1 -and
        [regex]::Matches($lower,'(?m)^pub fn set_host_nvidia\(').Count -eq 1 -and
        $lower -cmatch 'pub fn host_nvidia\(' -and $lower -cmatch 'fn user_zero_wanted\(') {
        $files.Remove($lowerPath)
    } elseif ([regex]::Matches($lower, '(?m)^static HOST_NVIDIA:').Count -ne 2 -or
        [regex]::Matches($lower, '(?m)^pub fn set_host_nvidia\(').Count -ne 2 -or
        -not $lower.Contains($extraState) -or -not $lower.Contains($extraSetter) -or
        $lower -cnotmatch 'pub fn host_nvidia\(' -or $lower -cnotmatch 'fn user_zero_wanted\(') { return $false }
    else { $files[$lowerPath] = $lower.Replace($extraState, '').Replace($extraSetter, '') }

    foreach ($path in $files.Keys) {
        $full = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($path)
        [IO.File]::WriteAllText($full, $files[$path], [Text.UTF8Encoding]::new($false))
    }
    Invoke-Checked git (@('add', '--') + @($files.Keys)) | Out-Host
    Write-Host 'Resolved #2811: use one NVIDIA capability and preserve both shader cache inputs.'
    return $true
}
