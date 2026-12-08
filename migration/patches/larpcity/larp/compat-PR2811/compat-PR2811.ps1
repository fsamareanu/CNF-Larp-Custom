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
