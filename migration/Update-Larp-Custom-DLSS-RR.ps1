#Requires -Version 5.1
<#
.SYNOPSIS
Builds upstream LARP main with the custom PRs, the DLSS RR port, and five DropItLikeItsHot fixes.

.DESCRIPTION
The checkout is separate from the stock updater. Each run fetches current
upstream main and the listed PR heads, then merges the PRs in order. A merge
conflict stops the update before installation. After the PRs, the updater
applies RicerBoy-DropItLikeItsHot-commit-5e7292bb73a159731933d811bf557787719bd534.patch from beside this script and then cherry-picks the
three pinned DropItLikeItsHot commits and two targeted source ports.
The additional XMA audio patch is excluded. The ports preserve existing PR logic.
Use -PatchOnly to stop after verifying and committing the full source stack.
The updater leaves your launch.ps1 and its environment settings in place.

The updater deploys the executable and generated replacement shaders after a
successful symbol-stripped release build. Use -BuildOnly to compile without installing.

.EXAMPLE
.\Update-Larp-Custom-DLSS-RR.ps1

.EXAMPLE
.\Update-Larp-Custom-DLSS-RR.ps1 -RunTests -BuildOnly
#>
[CmdletBinding()]
param(
    [string]$GameRoot,
    [string]$SourceRoot,
    [switch]$RunTests,
    [switch]$Resume,
    [switch]$Latest,
    [switch]$AuditOnly,
    [string]$AuditReview,
    [string]$FrozenInputs,
    [switch]$BuildOnly,
    [switch]$PatchOnly,
    [switch]$SkipPrecompile,
    [ValidateRange(1,64)][int]$PrecompileJobs = 8
)

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false
. (Join-Path $PSScriptRoot 'resolver\BuildLog.ps1')
if (-not $LarpBuildLogWorker) {
    Invoke-LarpBuildLogging -ScriptPath $PSCommandPath -Parameters $PSBoundParameters -SourceRoot $SourceRoot -Resume:$Resume
    return
}
if ($AuditReview) { $AuditReview = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($AuditReview) }
if ($FrozenInputs) { $FrozenInputs = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($FrozenInputs) }
. (Join-Path $PSScriptRoot 'resolver\RuntimeDeployment.ps1')
. (Join-Path $PSScriptRoot 'resolver\BuildValidation.ps1')
. (Join-Path $PSScriptRoot 'resolver\IntegrationAudit.ps1')
if (-not $Resume) {
    . (Join-Path $PSScriptRoot 'resolver\PerformanceDiscovery.ps1')
    Write-LarpPerformanceDiscovery (Join-Path $PSScriptRoot 'performance-candidates.json')
}
Enter-LarpBuildStage 'Validate updater inputs'
$legacyRepository = 'https://github.com/gamingwithhomie/larp.git'
$repository = 'https://github.com/larpcity/larp.git'
$dilihRepository = 'https://github.com/RicerBoy/DropItLikeItsHot.git'
$dilihHdrCommit = '451cf6b7ef8cad7be1a026e88c8ed33b0b8ff20f'
$dilihCommits = @(
    '2ef9123256876f48dc2d0bf76b8aef533f15b67f'  # Cancel uploads for released pieces
    '69564964ecc5dc3d030cfc547d02fa0506456e5f'  # Split oversized indirect dispatches into four
    $dilihHdrCommit                          # HDR paper white, display detection and metadata
    'dae497b13d5ff054c4841e0941eb4e80e16d3aec'  # Filled texture levels and culling pipeline waits
    'f0fcc23866c091b89c2273b7b5a88497009fa0bf'  # Offline pipeline precompile
)
$target = 'x86_64-pc-windows-msvc'
$mainRef = 'refs/remotes/origin/main'
# The original stack was verified on upstream main 6ef5191; 0cef672 changes only CI.
$prNumbers = @(
    1419, 1161, 1558              # Frame submission, Streamline; #1074/#1049 retired
    666, 996                     # Decompression and thread priority; #1549 is in main
    1534, 1403, 1450              # RAM retention and VRAM residency
    1413, 1313, 1108              # Pipeline and shader cache
    1955, 1552, 1308               # Audio, wait telemetry, bundled launchers
    1012, 1013                    # Medium, then large panel (#1011 is in main)
    432, 521                      # Tiled shadow translation, then replacement shader fixes
    # 1142, 1416, 1601, 1418      # Experimental HDR fixes, disabled after the visual regression
)

# Historical attempts retain #763 in its original slot; fresh builds use only #1955.
$previousPipelineOriginalPrs = @(1074, 1419, 1161, 1558, 1049) + @($prNumbers | Where-Object { $_ -notin @(1419,1161,1558) })
$historicalOriginalPrs = @($previousPipelineOriginalPrs | ForEach-Object { if ($_ -eq 1955) { 763 } else { $_ } })

# Measured performance candidates, appended after the original stack.
$historicalPerformancePrs = @(1964, 1965, 1966, 1926, 1874, 1983, 1959)
$previousPerformancePrs = @(1025, 759, 2264)
$preDecember8PerformancePrs = $previousPerformancePrs + @(2016)
$previousValidatedPerformancePrs = $preDecember8PerformancePrs + @(2811)
$previousHeapPerformancePrs = @(2999, 2843, 3090)
$previousReviewPerformancePrs = $previousHeapPerformancePrs + @(1432, 3157)
$previousNo3090PerformancePrs = @(2999, 2843, 1432, 3157)
$previousShadowAtlasPerformancePrs = @(2999, 2843, 1432, 3157, 1642, 1643)
$previousFogBoundsPerformancePrs = $previousShadowAtlasPerformancePrs + @(3096)
$latestPerformancePrs = $previousFogBoundsPerformancePrs + @(2998)
$newPerformancePrs = $previousValidatedPerformancePrs + $latestPerformancePrs
$performancePrs = $historicalPerformancePrs + $newPerformancePrs

# Load reviewed conflict rules separately from the build orchestration.
. (Join-Path $PSScriptRoot 'resolver\ReviewedRules.ps1')
. (Join-Path $PSScriptRoot 'resolver\ConflictHandlers.ps1')
. (Join-Path $PSScriptRoot 'resolver\FrozenPatchRepairs.ps1')
. (Join-Path $PSScriptRoot 'resolver\ShadowAtlasPort.ps1')
. (Join-Path $PSScriptRoot 'resolver\FogBoundsPort.ps1')
. (Join-Path $PSScriptRoot 'resolver\TranslationCache.ps1')
. (Join-Path $PSScriptRoot 'resolver\InputBackup.ps1')
. (Join-Path $PSScriptRoot 'resolver\BuildAttempt.ps1')
. (Join-Path $PSScriptRoot 'resolver\DilihReleasePorts.ps1')
if ($Resume -and $Latest) { throw 'Choose -Resume or -Latest, not both.' }

function Invoke-Checked {
    param([string]$Program, [string[]]$Arguments)

    $commandIndex = 0
    while ($Arguments[$commandIndex] -in @('-C', '-c')) { $commandIndex += 2 }
    $capture = ($Program -eq 'git' -and $Arguments[$commandIndex] -in @(
        'rev-parse', 'status', 'remote', 'ls-files', 'show', 'cat-file', 'merge-base',
        'hash-object', 'write-tree', 'commit-tree')) -or
        ($Program -in @('cargo', 'rustc') -and $Arguments[0] -in @('-V', '-Vv'))
    Invoke-LarpLoggedCommand $Program $Arguments -CaptureOutput:$capture
    if ($LASTEXITCODE -ne 0) {
        throw "$Program $($Arguments -join ' ') failed with exit code $LASTEXITCODE."
    }
}

# Documentation is not part of the compiled patch stack. Preserve current
# upstream text on conflicts, and reapply reviewed documentation hunks if safe.
# Never classify executable examples, source files, manifests or license files as docs.
# Windows PowerShell 5.1 can turn native stderr redirection into a terminating
# error under ErrorActionPreference=Stop, even when a nonzero exit is expected.
function Test-LarpGitApply {
    param([string[]]$Arguments)
    $previous = $ErrorActionPreference
    try {
        $ErrorActionPreference = 'Continue'
        $PSNativeCommandUseErrorActionPreference = $false
        Invoke-LarpLoggedCommand git $Arguments -CaptureOutput | Out-Null
        $code = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $previous
    }
    return ($code -eq 0)
}

function Test-LarpDocumentationPath {
    param([string]$Path)
    return ($Path -cmatch '(?i)^(?:[^/]+/)*[^/]+\.(?:md|markdown|rst|adoc)$' -or
        $Path -cmatch '(?i)^docs/(?:[^/]+/)*[^/]+\.txt$')
}

function Resolve-LarpDocumentationConflicts {
    param([string]$ReviewedPatch = '')
    $entries = @(Invoke-Checked git @('ls-files', '--unmerged'))
    $paths = @($entries | ForEach-Object { ($_ -split "`t", 2)[1] } | Where-Object {
        Test-LarpDocumentationPath $_
    } | Select-Object -Unique)
    foreach ($path in $paths) {
        $stages = @($entries | Where-Object { ($_ -split "`t", 2)[1] -ceq $path })
        # Only regular text files qualify; never automatically resolve symlinks.
        if (@($stages | Where-Object { $_ -cnotmatch '^100(?:644|755) [0-9a-f]{40} [123]\t' }).Count -gt 0) {
            continue
        }
        $ours = @($stages | Where-Object { $_ -cmatch '^100(?:644|755) [0-9a-f]{40} 2\t' })
        if ($ours.Count -eq 0) {
            Write-Warning "Documentation conflict: retaining upstream deletion of $path."
            Invoke-Checked git @('rm', '--', $path) | Out-Host
            continue
        }
        Invoke-Checked git @('checkout', '--ours', '--', $path) | Out-Host
        Invoke-Checked git @('add', '--', $path) | Out-Host
        # A reviewed documentation patch is optional, unlike the source patch.
        if ($ReviewedPatch -and $ReviewedPatch.Contains("diff --git a/$path b/$path")) {
            $tmpDoc = [IO.Path]::GetTempFileName()
            try {
                [IO.File]::WriteAllText($tmpDoc, ($ReviewedPatch -replace "`r`n", "`n") + "`n", [Text.UTF8Encoding]::new($false))
                if (Test-LarpGitApply -Arguments @('apply', '--cached', '--check', '--whitespace=nowarn', "--include=$path", $tmpDoc)) {
                    Invoke-Checked git @('apply', '--cached', '--whitespace=nowarn', "--include=$path", $tmpDoc) | Out-Host
                    Invoke-Checked git @('restore', '--worktree', '--', $path) | Out-Host
                    Write-Host "Documentation conflict: retained upstream and applied reviewed hunks in $path."
                } else {
                    Write-Warning "Documentation conflict: retained upstream $path; reviewed documentation hunks no longer match."
                }
            } finally {
                Remove-Item -LiteralPath $tmpDoc -ErrorAction SilentlyContinue
            }
        } else {
            Write-Warning "Documentation conflict: retained upstream $path; incoming conflicting documentation not applied."
        }
    }
}

function Resolve-KnownPrMerge {
    param([int]$PrNumber)

    # Reuse exact verified stages where available. Reviewed context and
    # semantic handlers also accept compatible source movement.
    $resolutions = Get-LarpResolutionRules
    # Resolve documentation independently before strict source conflict checks.
    $docResolution = $resolutions[$PrNumber]
    $docPatch = if ($docResolution) { $docResolution.Patch } else { '' }
    Resolve-LarpDocumentationConflicts -ReviewedPatch $docPatch
    if (@(Invoke-Checked git @('ls-files', '--unmerged')).Count -eq 0) { return $true }
    if (Resolve-LarpFrozenPort -PrNumber $PrNumber -MigrationRoot $PSScriptRoot) { return $true }

    if ($PrNumber -eq 2016) {
        return (Resolve-LarpTranslationCacheMerge @(Invoke-Checked git @('diff', '--name-only', '--diff-filter=U')))
    }

    if ($PrNumber -eq 2811) {
        return (Resolve-LarpNvidiaUserDataMerge)
    }

    if ($PrNumber -in @(2843,2999)) {
        $path = if ($PrNumber -eq 2843) { 'crates/larp-gpu/src/pipeline/manifest.rs' } else { 'crates/larp-gpu/src/heaps.rs' }
        $unmerged = @(Invoke-Checked git @('diff', '--name-only', '--diff-filter=U'))
        if ($unmerged.Count -ne 1 -or $unmerged[0] -cne $path) { return $false }
        $full = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($path)
        $source = [IO.File]::ReadAllText($full)
        if ($PrNumber -eq 2843) {
            $resolved = Merge-LarpRustStringArrayHeader $source 'RUNTIME_ONLY'
            $message = 'retain the runtime-only manifest exclusions from both sides'
        } else {
            $resolved = Merge-LarpPlacedHeapSizing $source
            $message = 'use per-kind heap capacity on demand and in the selected preallocator'
        }
        if ($null -eq $resolved) { return $false }
        [IO.File]::WriteAllText($full,$resolved,[Text.UTF8Encoding]::new($false))
        Invoke-Checked git @('add','--',$path) | Out-Host
        Assert-LarpMergeResolved
        Write-Host ('Resolved #{0}: {1}.' -f $PrNumber,$message)
        return $true
    }

    if ($PrNumber -eq 996) {
        $path = 'crates/larp-gpu/src/pipeline/make.rs'
        $conflicts = @(Invoke-Checked git @('diff', '--name-only', '--diff-filter=U'))
        if ($conflicts.Count -eq 1 -and $conflicts[0] -ceq $path) {
            $full = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($path)
            $source = [IO.File]::ReadAllText($full)
            $merged = Merge-LarpWorkerPriorityConflict $source
            if ($null -ne $merged) {
                [IO.File]::WriteAllText($full, $merged, [Text.UTF8Encoding]::new($false))
                Invoke-Checked git @('add','--',$path) | Out-Host
                Assert-LarpMergeResolved
                Write-Host 'Resolved #996: integrate the lowest idle priority through the upstream worker boost lifecycle.'
                return $true
            }
        }
    }

    if ($PrNumber -eq 759) {
        $halfEvidence = @'
100644 97f99ca86f6a2f4b2fca0510134859e477df3f32 1	crates/larp-gpu/src/shader_cache.rs
100644 c1dcd7a6140321882db70c3bf52f17ec9b8d2544 2	crates/larp-gpu/src/shader_cache.rs
100644 616db427f5a04f103b0c727b0bdbb2d2bde3ad8b 3	crates/larp-gpu/src/shader_cache.rs
100644 a593cfa293a4d1987808a863c844a11d5880cf5e 1	crates/larp-shader/src/emit/lower.rs
100644 e08a306fb22a7249ffa27381b4c4f1000dd8238c 2	crates/larp-shader/src/emit/lower.rs
100644 d28611bc04f67a03575e29a308ea3896cf3c123e 3	crates/larp-shader/src/emit/lower.rs
100644 819215e10312d7f1c2a3da746ca9db3f6de9f826 1	crates/larp-shader/src/emit/mod.rs
100644 e507761767bfa05135d5b14e33f3e3ecf208c73d 2	crates/larp-shader/src/emit/mod.rs
100644 b8e8476ab7f991609efe36b8d89a8150ce7a9ca1 3	crates/larp-shader/src/emit/mod.rs
'@
        $actual = @(Invoke-Checked git @('ls-files', '--unmerged'))
        $legacy = $halfEvidence -replace "`r`n", "`n"
        $updated = $legacy.Replace('e08a306fb22a7249ffa27381b4c4f1000dd8238c','f722a7e26e9cb45e696464d098abec57ebcbca11').Replace('d28611bc04f67a03575e29a308ea3896cf3c123e','cfe24a7bc9c0552fa918a4191449876e93e67cf7').Replace('e507761767bfa05135d5b14e33f3e3ecf208c73d','573f02133c73ed719ee871f96b169378f1a84314')
        $exports = @(
            "100644 35bd6d0e2330145db257fc349f84cfef97ae5ec4 1`tcrates/larp-gpu/src/lib.rs"
            "100644 feba23b0713070b91c88346234ee2d42e6b9fb6b 2`tcrates/larp-gpu/src/lib.rs"
            "100644 31b3d02640462b8546a71c48a5749e726d8b93cb 3`tcrates/larp-gpu/src/lib.rs"
        )
        $current = @'
100644 3ddd490a269f07210db71e6b820b7c36708e0b7a 1	crates/larp-gpu/src/lib.rs
100644 4d7d0953c60407e6d636885d0c9d76b5cc754747 2	crates/larp-gpu/src/lib.rs
100644 1d6154eeac3ea204ae666d3a59730ee93aab748b 3	crates/larp-gpu/src/lib.rs
100644 89c0405775e711be56dca7158071cc27d92e0bbc 1	crates/larp-gpu/src/shader_cache.rs
100644 82ccebe4316fc71b0b54198e9411d94ebb24a4a9 2	crates/larp-gpu/src/shader_cache.rs
100644 84b39e403c639c2178625c8bf3d12d2c36d79317 3	crates/larp-gpu/src/shader_cache.rs
100644 1f1323b82605c6c81d20583b36a1764a84bf003b 1	crates/larp-shader/src/emit/lower.rs
100644 f3f61deefc83de7239e1a9ccba461a82e7076988 2	crates/larp-shader/src/emit/lower.rs
100644 e3ae2f10be02f7c98d576e7ab658b337609e2b59 3	crates/larp-shader/src/emit/lower.rs
100644 da9dcd2ea425a40228c133e87298caa23de69472 1	crates/larp-shader/src/emit/mod.rs
100644 6c070bf4e447b5a25c6d7809eb1c59fe50ce9a47 2	crates/larp-shader/src/emit/mod.rs
100644 dac433dcff4e46440c5540e41a0787393bf622f3 3	crates/larp-shader/src/emit/mod.rs
'@ -replace "`r`n", "`n"
        $currentTests = @(
            '100644 f8ce959e951d6ee342d8112d3c07f1644589d1ba 1	apps/larp/src/translate.rs'
            '100644 c1583fe523bd12e9fdf2f360df423e3cd89bc3b3 2	apps/larp/src/translate.rs'
            '100644 96b804d49628cb7e907fc5b14bf404d8b91785c1 3	apps/larp/src/translate.rs'
            '100644 be553a49b645dc87c37525efe7c6cdc73067fde5 1	crates/larp-gpu/src/host.rs'
            '100644 4dc6862041c6929f7d548f7d9f6541540190603f 2	crates/larp-gpu/src/host.rs'
            '100644 19be5f541427ea449a2efa9fb966e1be24796bb5 3	crates/larp-gpu/src/host.rs'
        ) -join [char]10
        $extended = $currentTests + [char]10 + $current.Replace('f3f61deefc83de7239e1a9ccba461a82e7076988','b1473651ef21018048172404c57028c76a67385f')
        $isCurrent = ($actual -join "`n") -cin @($current,$extended)
        $isUpdated = $isCurrent -or ($actual -join "`n") -ceq (($exports + $updated) -join "`n")
        if (-not $isUpdated -and ($actual -join "`n") -cne $legacy) { return $false }
        $paths = @($actual | ForEach-Object { ($_ -split "`t", 2)[1] } | Select-Object -Unique)
        foreach ($path in $paths) {
            $full = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($path)
            $source = [IO.File]::ReadAllText($full)
            $blocks = @(Get-LarpConflictBlocks $source)
            if ($blocks.Count -ne 1) { throw "Unexpected FP16 conflict boundaries in $path." }
            $block = $blocks[0]
            $ours, $incoming = $block.Groups[1].Value, $block.Groups[2].Value
            if ($path -cin @('apps/larp/src/translate.rs','crates/larp-gpu/src/host.rs')) {
                $nl = if ($source.Contains([Environment]::NewLine)) { [Environment]::NewLine } else { [string][char]10 }
                if ($path.EndsWith('/translate.rs')) {
                    if (-not $ours.Contains('mod host_max_wave_tests') -or -not $incoming.Contains('configure_native16(')) { return $false }
                    $fixed = $ours + '}' + $nl + $nl + $incoming
                } else {
                    if (-not $ours.Contains('mod nvidia_driver_version_tests') -or -not $incoming.Contains('mod native16_tests')) { return $false }
                    $fixed = $ours + '    }' + $nl + '}' + $nl + $nl + '#[cfg(test)]' + $nl + $incoming
                }
                [IO.File]::WriteAllText($full,$source.Remove($block.Index,$block.Length).Insert($block.Index,$fixed),[Text.UTF8Encoding]::new($false))
                Invoke-Checked git @('add','--',$path) | Out-Host
                continue
            }
            if ($path.EndsWith('/lib.rs')) {
                $replacement = $incoming.Replace('on_alt_enter, on_every_report', 'on_alt_enter, on_background_thread, on_every_report')
            } elseif ($path.EndsWith('/mod.rs')) {
                $replacement = if ($isCurrent) {
                    $ours.Replace('pub use lower::{', 'pub use lower::{host_native16, set_host_native16, ')
                } else {
                    $ours.Replace('pub use lower::{', 'pub use lower::{host_native16, ').Replace('set_host_min_wave};', 'set_host_min_wave, set_host_native16};')
                }
            } elseif ($path.EndsWith('/lower.rs')) {
                # Git factors out the final brace shared by the pin-test module
                # and native16 test helper. Close the first item before joining.
                $suffix = $source.Substring($block.Index + $block.Length)
                if ($ours.TrimEnd() -cnotmatch 'assert!\(!waves_fixed_at\(32, 32, 0\)\);\r?\n    \}\z' -or
                    $incoming.TrimEnd() -cnotmatch '    f\(\)\z' -or $suffix -cnotmatch '^\}\r?\n') {
                    throw 'Unexpected shared closing brace in the FP16 lowering conflict.'
                }
                $newline = if ($source.Contains("`r`n")) { "`r`n" } else { "`n" }
                $replacement = $ours + '}' + $newline + $newline + $incoming
            } else {
                $replacement = $ours + $incoming
            }
            if (-not ($replacement.Contains('host_native16') -and ($replacement.Contains('pin_droppable') -or ($path.EndsWith('/lib.rs') -and $replacement.Contains('on_background_thread'))))) { throw "Missing FP16 or wave capability in $path." }
            $resolved = $source.Remove($block.Index, $block.Length).Insert($block.Index, $replacement)
            [IO.File]::WriteAllText($full, $resolved, [Text.UTF8Encoding]::new($false))
            Invoke-Checked git @('add', '--', $path) | Out-Host
        }
        if ($isUpdated) { Set-LarpNative16Default }
        Assert-LarpMergeResolved
        Write-Host 'Resolved #759: include native FP16 and fixed-wave capabilities in shader lowering and cache identity.'
        return $true
    }

    if ($PrNumber -eq 1874) {
        $shaderEvidence = @'
100644 652f97e4a7d422b55425978aff7c879d8650527c 1	crates/larp-shader/src/emit/lower.rs
100644 631321d1f048380aa550d1315f90d5e67e0f1180 2	crates/larp-shader/src/emit/lower.rs
100644 6500abec40bbd3125a0f30b268c6b6506298456a 3	crates/larp-shader/src/emit/lower.rs
100644 4ebb7d8653f2bafee50c816ed4ffe43a7c8bfa4b 1	crates/larp-shader/src/emit/mod.rs
100644 1313e4a2c5842781e3bcd6bc0833b735bab3feaa 2	crates/larp-shader/src/emit/mod.rs
100644 436e8ee50b995354032e5c2cc013b50a153cd769 3	crates/larp-shader/src/emit/mod.rs
'@
        Write-Host 'Review #1874 overlap with upstream #2233: preserve fixed lowering state, descriptor uniformity and seeded widening.'
        return Invoke-LarpReviewedMergePort -Expected ($shaderEvidence -split '\r?\n') `
            -PatchPath (Join-Path $PSScriptRoot 'ports\larpcity-larp-PR1874-upstream-2233.patch')
    }

    # Independent shader regression tests can share an attribute and closing brace.
    if ($PrNumber -in @(1964, 1966)) {
        $path = 'crates/larp-gpu/src/shader_replace.rs'
        $paths = @(Invoke-Checked git @('diff', '--name-only', '--diff-filter=U'))
        if ($paths.Count -eq 1 -and $paths[0] -ceq $path) {
            $full = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($path)
            $text = [IO.File]::ReadAllText($full).Replace("`r`n", "`n")
            if ($PrNumber -eq 1966) {
                $combined = Merge-LarpShaderReplacementPolicies $text
                if ($combined) {
                    [IO.File]::WriteAllText($full, $combined, [Text.UTF8Encoding]::new($false))
                    Invoke-Checked git @('add','--',$path) | Out-Host
                    Assert-LarpMergeResolved
                    Write-Host 'Resolved PR #1966: preserve both replacement-selection branches and their regression tests.'
                    return $true
                }
            }
            $blocks = @(Get-LarpConflictBlocks $text)
            $testName = if ($PrNumber -eq 1964) { 'b8f3f797_replace_policy_gates_to_verified_wave32_nvidia_by_default' } else { 'voxel_foliage_policy_gates_to_discrete_nvidia_with_env_overrides' }
            if ($blocks.Count -eq 1 -and
                $blocks[0].Groups[1].Value -cmatch '^    fn (screen_probes_barriers_quad_grad_decal_nans_and_structure_guards_stay_intact|wave_reduction_guards_and_single_thread_tile_writes_stay_intact|b8f3f797_replace_policy_gates_to_verified_wave32_nvidia_by_default)\(\) \{' -and
                $blocks[0].Groups[2].Value.StartsWith("    fn $testName() {")) {
                $fixed = Join-LarpReviewedRustTests $text '#\[test\]\s*\z' '^    }\n}(?:\n|\z)' "    }`n`n    #[test]`n"
                if ($fixed) {
                    [IO.File]::WriteAllText($full, $fixed, [Text.UTF8Encoding]::new($false))
                    Invoke-Checked git @('add','--',$path) | Out-Host
                    Assert-LarpMergeResolved
                    Write-Host "Resolved PR #$PrNumber by retaining both independent shader regression tests."
                    return $true
                }
            }
        }
    }

    # Older #1966 checkpoints retain their reviewed preimage fast path.
    if ($PrNumber -eq 1966) {
        $path1966 = 'crates/larp-gpu/src/shader_replace.rs'
        $entries1966 = @(Invoke-Checked git @('ls-files', '--unmerged'))
        $expected1966 = @'
100644 00814b1a2453e214de128f6d35c900b8b646e8ae 1	crates/larp-gpu/src/shader_replace.rs
100644 7c03b9acf41e0d98c6986911d0927dbbb02303a3 2	crates/larp-gpu/src/shader_replace.rs
100644 976e5438a27ad212aea742b68129e2ea992f362c 3	crates/larp-gpu/src/shader_replace.rs
'@
        $expectedLines1966 = @(($expected1966 -replace "`r`n", "`n") -split "`n")
        if (($entries1966 -join "`n") -ceq ($expectedLines1966 -join "`n") -or
            (Test-LarpReviewedConflictBodies -Expected $expectedLines1966 -Actual $entries1966)) {
            $full1966 = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($path1966)
            $raw1966 = [IO.File]::ReadAllText($full1966)
            $lf1966 = $raw1966.Replace("`r`n", "`n")
            $blocks1966 = @(Get-LarpConflictBlocks $lf1966)
            if ($blocks1966.Count -ne 1) { throw 'Unexpected PR 1966 conflict count.' }
            $m1966 = $blocks1966[0]
            $ours1966 = $m1966.Groups[1].Value
            $theirs1966 = $m1966.Groups[2].Value
            if (-not ($ours1966.StartsWith('    fn wave_reduction_guards_and_single_thread_tile_writes_stay_intact() {') -and
                $ours1966.TrimEnd().EndsWith('assert!(s_1f1f.contains("sqrt(max(far2, 0.0f))"));') -and
                $theirs1966.StartsWith('    fn voxel_foliage_policy_gates_to_discrete_nvidia_with_env_overrides() {') -and
                $theirs1966.TrimEnd().EndsWith('assert_eq!(voxel_foliage_policy("07c93bfb77fecebb", "pixel", Some("0"), true), VoxelFoliagePolicy::Use);'))) { throw 'Unexpected PR 1966 test conflict.' }
            $fixed1966 = Join-LarpReviewedRustTests $lf1966 '#\[test\]\s*\z' '^    }\n}(?:\n|\z)' "    }`n`n    #[test]`n"
            if (-not $fixed1966) { throw 'Unexpected PR 1966 shared test context.' }
            if ($raw1966.Contains("`r`n")) { $fixed1966 = $fixed1966.Replace("`n", "`r`n") }
            [IO.File]::WriteAllText($full1966,$fixed1966,[Text.UTF8Encoding]::new($false))
            Invoke-Checked git @('add','--',$path1966) | Out-Host
            Assert-LarpMergeResolved
            Write-Host 'Resolved PR #1966: retain wave-reduction guards and voxel-foliage policy tests.'
            return $true
        }
    }

    # PR 1413: retain world-load residency and speculative failure recovery,
    # while using the incoming writer-budget-aware helper. Preserve clean merges.
    if ($PrNumber -eq 1413) {
        $path1413 = 'crates/larp-gpu/src/pipeline/make.rs'
        $files = @(Invoke-Checked git @('diff','--name-only','--diff-filter=U'))
        if ($files.Count -eq 1 -and $files[0] -ceq $path1413) {
            $full = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($path1413)
            $latestWarmManifest = Merge-LarpManifestAndWriterBudget ([IO.File]::ReadAllText($full))
            if ($null -ne $latestWarmManifest) {
                [IO.File]::WriteAllText($full,$latestWarmManifest,[Text.UTF8Encoding]::new($false))
                Invoke-Checked git @('add','--',$path1413) | Out-Host
                Assert-LarpMergeResolved
                Write-Host 'Resolved #1413: preserve bounded blob warmup, manifest identity, speculative recovery and both regression sets.'
                return $true
            }
        }
        $entries1413 = @(Invoke-Checked git @('ls-files', '--unmerged'))
        $expected1413 = @'
100644 43be39c3c30635e86ae06f373f9a8ff6ab1aa348 1	crates/larp-gpu/src/pipeline/make.rs
100644 48321e76830417ec650cf1488d977f8702a67862 2	crates/larp-gpu/src/pipeline/make.rs
100644 33064a4c82bf6e9d313a756f5c1d7da3d68053d8 3	crates/larp-gpu/src/pipeline/make.rs
'@
        $expectedLines1413 = @(($expected1413 -replace "`r`n", "`n") -split "`n")
        if (($entries1413 -join "`n") -ceq ($expectedLines1413 -join "`n") -or
            (Test-LarpReviewedConflictBodies -Expected $expectedLines1413 -Actual $entries1413)) {
            $full1413 = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($path1413)
            $raw1413 = [IO.File]::ReadAllText($full1413)
            $lf1413 = $raw1413.Replace("`r`n", "`n")
            $blocks1413 = [regex]::Matches($lf1413, '(?ms)^<<<<<<<[^\n]*\n(.*?)^=======[^\n]*\n(.*?)^>>>>>>>[^\n]*(?:\n|$)')
            if ($blocks1413.Count -ne 1) { throw 'Unexpected PR 1413 conflict count.' }
            $m1413 = $blocks1413[0]
            $ours1413 = $m1413.Groups[1].Value
            $theirs1413 = $m1413.Groups[2].Value
            $old1413 = @'
        let warming = self.needs_blob_only(keep_resident);
        let (mut made, passed) = super::blobs::unless_on_disk(warming, host);
        if passed {
            if self.release_if_unasked(keep_resident) {
                let (lock, done) = &DONE;
                let _held = lock.lock().unwrap_or_else(|e| e.into_inner());
                done.notify_all();
                return;
            }
            made = host();
        }
'@
            $old1413 = $old1413.Replace("`r`n", "`n")
            $incoming1413 = @'
        let keep_resident = compute || keep_quad || keep_graphics_pipelines() || keep_drawn;
        let Some(made) = self.compile_or_skip_warmup(
            keep_resident,
            super::blobs::budget_has_room,
            host,
        ) else {
            let (lock, done) = &DONE;
            let _held = lock.lock().unwrap_or_else(|e| e.into_inner());
            done.notify_all();
            return;
        };
'@
            $incoming1413 = $incoming1413.Replace("`r`n", "`n")
            if ($theirs1413.TrimEnd("`n") -cne $incoming1413 -or
                -not $ours1413.Contains('let keep_resident = compute || speculative || keep_quad || keep_graphics_pipelines() || keep_drawn || world;') -or
                -not $ours1413.Contains('if speculative && made.is_none() {') -or
                $ours1413.IndexOf($old1413,[StringComparison]::Ordinal) -lt 0 -or
                $ours1413.IndexOf($old1413,[StringComparison]::Ordinal) -ne $ours1413.LastIndexOf($old1413,[StringComparison]::Ordinal)) { throw 'Unexpected PR 1413 warmup conflict.' }
            # Borrow the callable: speculative recovery may invoke host again.
            $new1413 = $incoming1413.Substring($incoming1413.IndexOf('        let Some(made)')).Replace('Some(made)', 'Some(mut made)').Replace('            host,','            &host,')
            $replacement1413 = $ours1413.Replace($old1413,$new1413)
            $fixed1413 = $lf1413.Remove($m1413.Index,$m1413.Length).Insert($m1413.Index,$replacement1413)
            foreach ($required1413 in @('fn compile_or_skip_warmup<T>', 'if warming && !budget_has_room()', 'if speculative && made.is_none()', 'prefetch::release_failed(self)', 'prefetch::completed(self)', 'WORLD_LOAD_KEPT.fetch_add', 'fn saturated_blob_budget_skips_blob_only_warmup_without_blocking_draw_requests()', 'mod leave_out_tests')) {
                if (-not $fixed1413.Contains($required1413)) { throw "PR 1413 lost required code: $required1413" }
            }
            if ($fixed1413 -match '(?m)^<<<<<<<|^=======|^>>>>>>>') { throw 'Conflict markers remain in PR 1413.' }
            if ($raw1413.Contains("`r`n")) { $fixed1413 = $fixed1413.Replace("`n", "`r`n") }
            [IO.File]::WriteAllText($full1413,$fixed1413,[Text.UTF8Encoding]::new($false))
            Invoke-Checked git @('add','--',$path1413) | Out-Host
            Assert-LarpMergeResolved
            Write-Host 'Resolved PR #1413: preserve writer budget, speculative recovery, world residency and both test suites.'
            return $true
        }
    }

    # PR 1534: independent test modules appended at EOF. Preserve clean merges.
    if ($PrNumber -eq 1534) {
        $path1534 = 'crates/larp-gpu/src/cardzones.rs'
        $entries1534 = @(Invoke-Checked git @('ls-files', '--unmerged'))
        $expected1534 = @'
100644 5cf3ff738b8ba79fef948e9273045c1faff9efc2 1	crates/larp-gpu/src/cardzones.rs
100644 17742e7b2856027515975a4cc73981f7e3a363b0 2	crates/larp-gpu/src/cardzones.rs
100644 f96bef0a9b0039316acfd3a4d1bf1b40ea4c8769 3	crates/larp-gpu/src/cardzones.rs
'@
        $expectedLines1534 = @(($expected1534 -replace "`r`n", "`n") -split "`n")
        if (($entries1534 -join "`n") -ceq ($expectedLines1534 -join "`n") -or
            (Test-LarpReviewedConflictBodies -Expected $expectedLines1534 -Actual $entries1534)) {
            $full1534 = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($path1534)
            $raw1534 = [IO.File]::ReadAllText($full1534)
            $lf1534 = $raw1534.Replace("`r`n", "`n")
            $blocks1534 = @(Get-LarpConflictBlocks $lf1534)
            if ($blocks1534.Count -ne 1) { throw 'Unexpected PR 1534 conflict count.' }
            $m1534 = $blocks1534[0]
            $ours1534 = $m1534.Groups[1].Value
            $theirs1534 = $m1534.Groups[2].Value
            if (-not ($ours1534.StartsWith("mod name_tests {`n") -and
                $ours1534.Contains('mod owner_landed_tests {') -and
                $ours1534.TrimEnd().EndsWith('assert!(summed(name).is_none(), "{name}");' + "`n        }") -and
                $theirs1534.StartsWith("mod tests {`n") -and
                $theirs1534.Contains('fn return_spare_caps_retained_layers_at_max()') -and
                $theirs1534.Contains('fn return_spare_bounds_retained_bytes_under_high_water_frame()') -and
                $theirs1534.TrimEnd().EndsWith('assert_eq!(spare.bytes, 0);'))) { throw 'Unexpected PR 1534 test conflict.' }
            $fixed1534 = Join-LarpReviewedRustTests $lf1534 '#\[cfg\(test\)\]\s*\z' '^    }\n}(?:\n|\z)' "    }`n}`n`n#[cfg(test)]`n"
            if (-not $fixed1534) { throw 'Unexpected PR 1534 shared test-module context.' }
            foreach ($required1534 in @('struct SpareLayers', 'fn return_spare(', 'MAX_SPARE_BYTES', 'fn clear_marks(', 'return_spare(layers);', 'return_spare(done);')) {
                if (-not $fixed1534.Contains($required1534)) { throw "PR 1534 lost required code: $required1534" }
            }
            if ($fixed1534 -match '(?m)^<<<<<<<|^=======|^>>>>>>>') { throw 'Conflict markers remain in PR 1534.' }
            if ($raw1534.Contains("`r`n")) { $fixed1534 = $fixed1534.Replace("`n", "`r`n") }
            [IO.File]::WriteAllText($full1534, $fixed1534, [Text.UTF8Encoding]::new($false))
            Invoke-Checked git @('add', '--', $path1534) | Out-Host
            Assert-LarpMergeResolved
            Write-Host 'Resolved PR #1534: preserve upstream GPU timing tests and incoming spare-layer memory tests.'
            return $true
        }
    }

    # PR 1049: merge the speculative and world-load residency policies.
    # Match the complete reviewed conflict bodies rather than stage-2 hashes.
    # Keep Git's cleanly merged first-use tracking and retry logic intact.
    if ($PrNumber -eq 1049) {
        $path1049 = 'crates/larp-gpu/src/pipeline/make.rs'
        $entries1049 = @(Invoke-Checked git @('ls-files', '--unmerged'))
        $expected1049 = @'
100644 43be39c3c30635e86ae06f373f9a8ff6ab1aa348 1	crates/larp-gpu/src/pipeline/make.rs
100644 3bd566394636253c0ffffa3876d94f1db5b3bf3e 2	crates/larp-gpu/src/pipeline/make.rs
100644 456cf065c4dc8c7b5446184df4c344f2eeebe554 3	crates/larp-gpu/src/pipeline/make.rs
'@
        $expectedLines1049 = @(($expected1049 -replace "`r`n", "`n") -split "`n")
        if (($entries1049 -join "`n") -ceq ($expectedLines1049 -join "`n") -or
            (Test-LarpReviewedConflictBodies -Expected $expectedLines1049 -Actual $entries1049)) {
            $full1049 = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($path1049)
            $raw1049 = [IO.File]::ReadAllText($full1049)
            $lf1049 = $raw1049.Replace("`r`n", "`n")
            $blocks1049 = [regex]::Matches($lf1049, '(?ms)^<<<<<<<[^\n]*\n(.*?)^=======[^\n]*\n(.*?)^>>>>>>>[^\n]*(?:\n|$)')
            if ($blocks1049.Count -ne 1) { throw 'Unexpected PR 1049 conflict count.' }
            $m1049 = $blocks1049[0]
            $ours1049 = @'
        // One the title created during its world's load (`LARP_KEEP_WORLD_LOAD`)
        // is made and kept too, as if a draw had asked for it, under the same
        // commit guard as the drawn ones and the quad mask variants.
        let world = !compute
            && kept_under_commit_guard(self.world.load(Ordering::Relaxed), DRAWN_COMMIT_LOW.load(Ordering::Relaxed));
        let keep_resident = compute || keep_quad || keep_graphics_pipelines() || keep_drawn || world;
'@
            $theirs1049 = '        let keep_resident = compute || speculative || keep_quad || keep_graphics_pipelines() || keep_drawn;'
            if ($m1049.Groups[1].Value.TrimEnd("`n") -cne ($ours1049 -replace "`r`n", "`n") -or
                $m1049.Groups[2].Value.TrimEnd("`n") -cne $theirs1049) { throw 'Unexpected PR 1049 residency conflict.' }
            $replacement1049 = $m1049.Groups[1].Value.Replace('compute || keep_quad ||', 'compute || speculative || keep_quad ||')
            $fixed1049 = $lf1049.Remove($m1049.Index, $m1049.Length).Insert($m1049.Index, $replacement1049)
            foreach ($required1049 in @('first_use: prefetch::FirstUse::default()', 'if speculative && made.is_none()', 'prefetch::release_failed(self)', 'prefetch::completed(self)', 'WORLD_LOAD_KEPT.fetch_add', '(keep_drawn || keep_quad || world)')) {
                if (-not $fixed1049.Contains($required1049)) { throw "PR 1049 lost required code: $required1049" }
            }
            if ($fixed1049 -match '(?m)^<<<<<<<|^=======|^>>>>>>>') { throw 'Conflict markers remain in PR 1049.' }
            if ($raw1049.Contains("`r`n")) { $fixed1049 = $fixed1049.Replace("`n", "`r`n") }
            [IO.File]::WriteAllText($full1049, $fixed1049, [Text.UTF8Encoding]::new($false))
            Invoke-Checked git @('add', '--', $path1049) | Out-Host
            Assert-LarpMergeResolved
            Write-Host 'Resolved PR #1049: preserve speculative lookahead and guarded world-load residency.'
            return $true
        }
    }

    # PR 1959: retain the PR 1983 retirement buckets and use the async-safe target.
    if ($PrNumber -eq 1959) {
        $expected1959 = @'
100644 a3a08b04c159d942d056fff8aaf416fbb79b9783 1	crates/larp-gpu/src/host.rs
100644 d29420c9a1fac485956bf895922f23024ea30dc7 2	crates/larp-gpu/src/host.rs
100644 be29e9fc03a49451a2aa9660efc52094a9c588a9 3	crates/larp-gpu/src/host.rs
'@
        $actual1959 = @(Invoke-Checked git @('ls-files', '--unmerged')) -join "`n"
        $expectedLatest1959 = @'
100644 a3a08b04c159d942d056fff8aaf416fbb79b9783 1	crates/larp-gpu/src/host.rs
100644 b142cdeaad8f6840ae26868ec495b1a4218637e5 2	crates/larp-gpu/src/host.rs
100644 be29e9fc03a49451a2aa9660efc52094a9c588a9 3	crates/larp-gpu/src/host.rs
100644 5f65ad9bd387163d1ea244c3f42f3ad6b43cbeb5 1	crates/larp-gpu/src/queue.rs
100644 70bf143c7916ba570caa5305e13eae3dd9e626dd 2	crates/larp-gpu/src/queue.rs
100644 db8a14cafe7fc046f7c1078d46e1cf337d0ee788 3	crates/larp-gpu/src/queue.rs
'@
        $expectedIndexed1959 = $expectedLatest1959.Replace("b142cdeaad8f6840ae26868ec495b1a4218637e5", "97002def413b4c195e678debce040c9377159e0b")
        $expectedPix1959 = $expectedLatest1959.Replace('b142cdeaad8f6840ae26868ec495b1a4218637e5', '9598733a8ed913588a3e0b9069ea13a44d520fb0').Replace('70bf143c7916ba570caa5305e13eae3dd9e626dd', '10fe341fe3951a4367d68a002f3238b2ae02b165')
        $registered1959 = Test-LarpReviewedStage2Evolution -Expected ($expectedPix1959 -split '\r?\n') -Actual ($actual1959 -split '\r?\n')
        $pix1959 = $registered1959 -or $actual1959 -ceq ($expectedPix1959 -replace "`r`n", "`n")
        $indexed1959 = $pix1959 -or $actual1959 -ceq ($expectedIndexed1959 -replace "`r`n", "`n")
        $hasQueue1959 = $indexed1959 -or $actual1959 -ceq ($expectedLatest1959 -replace "`r`n", "`n")
        if (-not $hasQueue1959 -and $actual1959 -cne ($expected1959 -replace "`r`n", "`n")) { return $false }
        $path1959 = 'crates/larp-gpu/src/host.rs'
        $full1959 = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($path1959)
        $raw1959 = [IO.File]::ReadAllText($full1959)
        $fixed1959 = $raw1959.Replace("`r`n", "`n")
        $pattern1959 = '(?ms)^<<<<<<<[^\n]*\n(.*?)^=======[^\n]*\n(.*?)^>>>>>>>[^\n]*(?:\n|$)'
        $blocks1959 = [regex]::Matches($fixed1959, $pattern1959)
        $count1959 = if ($registered1959) { 5 } elseif ($indexed1959) { 3 } else { 2 }
        if ($blocks1959.Count -ne $count1959) { throw 'Unexpected PR 1959 conflict count' }
        for ($i1959 = $blocks1959.Count - 1; $i1959 -ge 0; $i1959--) {
            $m1959 = $blocks1959[$i1959]
            $ours1959 = $m1959.Groups[1].Value
            $theirs1959 = $m1959.Groups[2].Value
            if ($registered1959 -and $i1959 -lt 4) {
                if ($ours1959 -cnotmatch 'try_enter_idle_retire_gate\(\)|win\.retired_contiguous' -or
                    $theirs1959 -cnotmatch 'crate::queue::has_pending_async_work\(\)|\.push\(\(target,') {
                    throw 'Unexpected async retirement and registration overlap.'
                }
                $fixed1959 = $fixed1959.Remove($m1959.Index,$m1959.Length).Insert($m1959.Index,$ours1959)
                continue
            }
            if ($i1959 -eq ($count1959 - 1) -and $indexed1959) {
                if ($ours1959.Trim() -cne 'for r_idx in 0..count {' -or $theirs1959.Trim() -cne "let early_signal = crate::perf_flags::opt_early_copy_flush();`n        for run in &mut runs {") { throw 'Unexpected PR 1959 indexed copy loop' }
                $replacement1959 = "        let early_signal = crate::perf_flags::opt_early_copy_flush();`n" + $ours1959
                $fixed1959 = $fixed1959.Remove($m1959.Index, $m1959.Length).Insert($m1959.Index, $replacement1959)
                continue
            }
            if ($i1959 -eq 0) {
                if (-not ($ours1959.Contains('.entry(started)') -and $ours1959.Contains('.push(Retired(Box::new(object)));') -and $theirs1959.Contains('.push((target, Retired(Box::new(object))));'))) { throw 'Unexpected PR 1959 retire conflict' }
            } else {
                if (-not ($ours1959.Contains('.entry(started)') -and $ours1959.Contains('.push((bytes, Box::new(object)));') -and $theirs1959.Contains('.push((target, bytes, Box::new(object)));'))) { throw 'Unexpected PR 1959 retire_release conflict' }
            }
            $replacement1959 = $ours1959.Replace('.entry(started)', '.entry(target)')
            $fixed1959 = $fixed1959.Remove($m1959.Index, $m1959.Length).Insert($m1959.Index, $replacement1959)
        }
        if ($indexed1959) {
            $startCopy1959 = $fixed1959.IndexOf('pub(crate) fn copy_send_refs(')
            $endCopy1959 = $fixed1959.IndexOf('fn behind_copies(', $startCopy1959)
            if ($startCopy1959 -lt 0 -or $endCopy1959 -le $startCopy1959) { throw 'Unexpected copy submission layout.' }
            $copy1959 = $fixed1959.Substring($startCopy1959, $endCopy1959 - $startCopy1959)
            $newCopy1959 = $copy1959.Replace('if early_signal && !runs.is_empty() {', 'if early_signal && count != 0 {')
            foreach ($required in @('copy_stream::prepare(', 'for r_idx in 0..count {', 'emit_run(&list, r_idx, &mut local);', 'if !early_signal {', 'if early_signal && count != 0 {', 'self.signal_copy_queue_now();')) {
                if (-not $newCopy1959.Contains($required)) { throw "PR 1959 lost required copy logic: $required" }
            }
            if ($newCopy1959.Contains('emit_run(&list, run,') -or $newCopy1959.Contains('runs.is_empty()') -or $newCopy1959.Contains('for run in &mut runs')) { throw 'Obsolete copy-run API remains.' }
            $fixed1959 = $fixed1959.Remove($startCopy1959,$copy1959.Length).Insert($startCopy1959,$newCopy1959)
            Write-Host 'Resolved PR #1959 indexed copy runs with early fence signaling.'
        }
        if ($registered1959) {
            $fixed1959 = Set-LarpUniqueText $fixed1959 'struct ActiveGuard {' 'pub(crate) struct ActiveGuard {'
            $fixed1959 = Set-LarpUniqueText $fixed1959 'fn enter_submit_guard() -> ActiveGuard {' 'pub(crate) fn enter_submit_guard() -> ActiveGuard {'
            $fixed1959 = Set-LarpUniqueText $fixed1959 'pub(crate) fn safe_async_retire_target(' "#[cfg(test)]`npub(crate) fn safe_async_retire_target("
        }
        if ($fixed1959 -match '(?m)^<<<<<<<|^=======|^>>>>>>>') { throw 'Conflict markers remain in PR 1959' }
        if ($raw1959.Contains("`r`n")) { $fixed1959 = $fixed1959.Replace("`n", "`r`n") }
        [IO.File]::WriteAllText($full1959, $fixed1959, [Text.UTF8Encoding]::new($false))
        Invoke-Checked git @('add', '--', $path1959) | Out-Host
        if ($hasQueue1959) {
            $queuePath1959 = 'crates/larp-gpu/src/queue.rs'
            $queueFull1959 = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($queuePath1959)
            $queueRaw1959 = [IO.File]::ReadAllText($queueFull1959)
            $queueLf1959 = $queueRaw1959.Replace("`r`n", "`n")
            $queueBlocks1959 = [regex]::Matches($queueLf1959, $pattern1959)
            $queueCount1959 = if ($pix1959) { 2 } else { 1 }
            if ($queueBlocks1959.Count -ne $queueCount1959) { throw 'Unexpected PR 1959 queue conflict count' }
            $qm1959 = $queueBlocks1959[$queueCount1959 - 1]
            $qo1959 = $qm1959.Groups[1].Value
            $qt1959 = $qm1959.Groups[2].Value
            $queueReplacement1959 = $qo1959 + "    }`n`n" + $qt1959
            if ($pix1959) {
                if (-not ($qo1959.Contains('fn old_and_newer_queue_marker_slots_match_title_layout()') -and
                    $qo1959.Contains('fn suspend_returns_once_the_flights_in_the_air_have_landed()') -and
                    $qo1959.TrimEnd().EndsWith('assert!(asked.elapsed() < Duration::from_secs(2));') -and
                    $qt1959.StartsWith('    fn copied_planes_preserve_base_selection_after_caller_stack_is_cleared()') -and
                    $qt1959.Contains('fn com_hold_keeps_fence_alive_until_async_worker_finishes_signal_and_flush()'))) { throw 'Unexpected PIX and async test conflict.' }
                $lastSignal1959 = '        assert_eq!(signal(q, progress, 20), S_OK);'
                if (-not $qo1959.Contains($lastSignal1959)) { throw 'Missing terminal PIX test signal.' }
                $qo1959 = $qo1959.Replace($lastSignal1959, $lastSignal1959 + "`n        flush_async_if_external();")
                $queueReplacement1959 = $qo1959 + "    }`n`n    #[test]`n" + $qt1959
            } elseif (-not ($qo1959.Contains('fn suspend_returns_once_the_flights_in_the_air_have_landed()') -and
                $qo1959.TrimEnd().EndsWith('assert!(asked.elapsed() < Duration::from_secs(2));') -and
                $qt1959.Contains('fn copied_planes_preserve_base_selection_after_caller_stack_is_cleared()') -and
                $qt1959.Contains('fn com_hold_keeps_fence_alive_until_async_worker_finishes_signal_and_flush()') -and
                $qt1959.TrimEnd().EndsWith('assert_eq!(release_fn(fence_out), 0);'))) { throw 'Unexpected PR 1959 queue test conflict' }
            $queueFixed1959 = $queueLf1959.Remove($qm1959.Index, $qm1959.Length).Insert($qm1959.Index, $queueReplacement1959)
            if ($pix1959) {
                $markerBlock1959 = $queueBlocks1959[0]
                $pixBody1959 = $markerBlock1959.Groups[1].Value
                $signal1959 = $pixBody1959.LastIndexOf('extern "system" fn signal(')
                $inner1959 = 'fn signal_inner(this: This, fence: This, value: u64) -> HRESULT {'
                if ($signal1959 -lt 0 -or -not $markerBlock1959.Groups[2].Value.Contains($inner1959)) { throw 'Unexpected PIX marker and signal conflict.' }
                $pixAnchor1959 = "    let q = queue(this);`n    let op = pix_op_from(marker);"
                $pixPrefix1959 = $pixBody1959.Substring(0, $signal1959)
                if (-not $pixPrefix1959.Contains($pixAnchor1959)) { throw 'Missing PIX forwarding anchor.' }
                $pixPrefix1959 = $pixPrefix1959.Replace($pixAnchor1959, "    // Order marker submission after prior async waits and signals.`n    flush_async_if_external();`n" + $pixAnchor1959)
                $queueFixed1959 = $queueFixed1959.Remove($markerBlock1959.Index, $markerBlock1959.Length).Insert($markerBlock1959.Index, $pixPrefix1959 + $inner1959 + "`n")
            }
            if ($registered1959) {
                $queueFixed1959 = Merge-LarpAsyncRegistration $queueFixed1959
            }
            if ($queueFixed1959 -match '(?m)^<<<<<<<|^=======|^>>>>>>>') { throw 'Conflict markers remain in PR 1959 queue' }
            if ($queueRaw1959.Contains("`r`n")) { $queueFixed1959 = $queueFixed1959.Replace("`n", "`r`n") }
            [IO.File]::WriteAllText($queueFull1959, $queueFixed1959, [Text.UTF8Encoding]::new($false))
            Invoke-Checked git @('add', '--', $queuePath1959) | Out-Host
            Write-Host 'Resolved PR #1959 queue: retain upstream suspend test and both incoming async tests.'
        }
        if (@(Invoke-Checked git @('ls-files', '-u')).Count -gt 0) { throw 'Unmerged PR 1959 entries remain' }
        Invoke-Checked git @('diff', '--cached', '--check') | Out-Host
        Write-Host 'Resolved PR #1959: preserve retirement buckets and use async-safe submission targets.'
        return $true
    }

    # PR 1983: keep the existing atomic descriptor return and budgeted writer.
    if ($PrNumber -eq 1983) {
        $files = @(Invoke-Checked git @('diff','--name-only','--diff-filter=U'))
        if (($files -join '|') -ceq 'crates/larp-gpu/src/host.rs|crates/larp-gpu/src/pipeline/blobs.rs') {
            $gpuHost,$blobs = $files
            $hostPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($gpuHost)
            $blobPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($blobs)
            $source = (Invoke-Checked git @('show',":2:$gpuHost")) -join "`n"
            $source += "`n"
            $merged = Merge-LarpRetirementBuckets ([IO.File]::ReadAllText($hostPath)) $source
            $blobSource = [IO.File]::ReadAllText($blobPath).Replace("`r`n","`n")
            $conflict = @(Get-LarpConflictBlocks $blobSource)
            if ($merged -and $conflict.Count -eq 1 -and $conflict[0].Groups[1].Value -cmatch '^\s*writer\(\)' -and
                $conflict[0].Groups[2].Value.Contains('crate::host::background_thread();') -and
                $blobSource.Contains('fn writer()') -and $blobSource.Contains('fn budget_has_room()')) {
                $m = $conflict[0]
                $blobSource = $blobSource.Remove($m.Index,$m.Length).Insert($m.Index,$m.Groups[1].Value)
                $writer = [regex]::Matches($blobSource,'(?ms)^fn writer\(\).*?^\}')
                if ($writer.Count -ne 1) { return $false }
                if (!$writer[0].Value.Contains('crate::host::background_thread();')) {
                    $spawn = [regex]::Matches($writer[0].Value,'(?m)\.spawn\(move \|\| \{[^\S\n]*\n([ \t]*)')
                    if ($spawn.Count -ne 1) { return $false }
                    $blobSource = $blobSource.Insert(($writer[0].Index + $spawn[0].Index + $spawn[0].Length),
                        ("crate::host::background_thread();`n" + $spawn[0].Groups[1].Value))
                }
                [IO.File]::WriteAllText($hostPath,$merged,[Text.UTF8Encoding]::new($false))
                [IO.File]::WriteAllText($blobPath,$blobSource,[Text.UTF8Encoding]::new($false))
                Invoke-Checked git (@('add','--') + $files) | Out-Host
                Assert-LarpMergeResolved
                Write-Host 'Resolved #1983: preserve submission registration and add ordered retirement buckets and budgeted writer placement.'
                return $true
            }
        }
        $expected1983 = @'
100644 ff53cb9e549df159998ee8dc3caf460c15e8fd37 1	crates/larp-gpu/src/descriptor/host.rs
100644 0ce8bc525319ff49506f42e38f4c53767873e731 2	crates/larp-gpu/src/descriptor/host.rs
100644 5407734685f1d4f14d62bdd8f9a12e21e8af6622 3	crates/larp-gpu/src/descriptor/host.rs
100644 c755eeef1bd22df85c36524c702987e35f5c949b 1	crates/larp-gpu/src/lib.rs
100644 f2c9ec9e33902e9ac5c2145d52a3c649c707b69f 2	crates/larp-gpu/src/lib.rs
100644 777b3aec092232fe27163ac1d09d313e1e0efb97 3	crates/larp-gpu/src/lib.rs
100644 5d0faa6469d5ee8e74c50b0c6f38ea2a563e9cbc 1	crates/larp-gpu/src/pipeline/blobs.rs
100644 37c6b0c4b06a6c58780366202a7d38db268ee58a 2	crates/larp-gpu/src/pipeline/blobs.rs
100644 e57dda7a335562eb8c3ab7168867ec39d2207283 3	crates/larp-gpu/src/pipeline/blobs.rs
100644 e05e530782bf034c62959a16de9ed2f3c3b2ffe8 1	crates/larp-hle/src/modules/placement.rs
100644 ee90ca8ad3b7456e0ccff219a7a7eeba78ebb9d7 2	crates/larp-hle/src/modules/placement.rs
100644 11e04a2aaf8353b8d2d9425dcb58d6af9ab85139 3	crates/larp-hle/src/modules/placement.rs
'@
        $actual1983 = @(Invoke-Checked git @('ls-files', '--unmerged')) -join "`n"
        # Upstream can merge some of the previously conflicting files cleanly.
        # Accept only complete, exact reviewed stage triplets for remaining paths.
        $expectedLines1983 = @(($expected1983 -replace "`r`n", "`n") -split "`n")
        $actualLines1983 = @($actual1983 -split "`n")
        $updatedWriter1983 = @'
100644 5d0faa6469d5ee8e74c50b0c6f38ea2a563e9cbc 1	crates/larp-gpu/src/pipeline/blobs.rs
100644 37c6b0c4b06a6c58780366202a7d38db268ee58a 2	crates/larp-gpu/src/pipeline/blobs.rs
100644 e57dda7a335562eb8c3ab7168867ec39d2207283 3	crates/larp-gpu/src/pipeline/blobs.rs
'@
        if ($actual1983 -ceq ($updatedWriter1983 -replace "`r`n", "`n")) {
            $expectedLines1983 = @($updatedWriter1983 -split '\r?\n')
        }
        $paths1983 = @($actualLines1983 | ForEach-Object { ($_ -split "`t", 2)[1] } | Select-Object -Unique)
        foreach ($reviewPath1983 in $paths1983) {
            $expectedTriplet1983 = @($expectedLines1983 | Where-Object { ($_ -split "`t", 2)[1] -ceq $reviewPath1983 })
            $actualTriplet1983 = @($actualLines1983 | Where-Object { ($_ -split "`t", 2)[1] -ceq $reviewPath1983 })
            if ($expectedTriplet1983.Count -ne 3 -or ($actualTriplet1983 -join "`n") -cne ($expectedTriplet1983 -join "`n")) { return $false }
        }
        $pattern1983 = '(?ms)^<<<<<<<[^\n]*\n(.*?)^=======[^\n]*\n(.*?)^>>>>>>>[^\n]*(?:\n|$)'
        foreach ($path1983 in $paths1983) {
            $full1983 = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($path1983)
            $raw1983 = [IO.File]::ReadAllText($full1983)
            $lf1983 = $raw1983.Replace("`r`n", "`n")
            $blocks1983 = [regex]::Matches($lf1983, $pattern1983)
            if ($path1983 -ceq 'crates/larp-hle/src/modules/placement.rs') {
                if ($blocks1983.Count -ne 3) { throw 'Unexpected PR 1983 placement conflict count.' }
                $fixedPlacement = $lf1983
                for ($i = 2; $i -ge 0; $i--) {
                    $m = $blocks1983[$i]
                    $o = $m.Groups[1].Value
                    $t = $m.Groups[2].Value
                    if ($i -eq 0) {
                        if (-not ($o.Contains('let mode = parse_mode(') -and $t.Contains('Mode::Fast { explicit: true }'))) { throw 'Unexpected placement mode conflict.' }
                        $replacement = $o
                    } elseif ($i -eq 1) {
                        if (-not ($o.Contains('fn parse_mode(') -and $t.Contains('fn select_masks(') -and $t.Contains('fn bg_cores_free()'))) { throw 'Unexpected placement helper conflict.' }
                        $replacement = $o.Replace('_ => Mode::Fast,', 'Some("fast") => Mode::Fast { explicit: true },__NEWLINE__        _ => Mode::Fast { explicit: false },').Replace('__NEWLINE__', "`n") + $t
                    } else {
                        if (-not ($o.Contains('fn cores_mode_reads_each_word_whatever_its_case()') -and $t.Contains('Masks, largest_cache_mask, select_masks'))) { throw 'Unexpected placement tests conflict.' }
                        $replacement = $o.Replace('CONSOLE_PROCESSORS, Mode, largest_cache_mask, parse_mode','CONSOLE_PROCESSORS, Masks, Mode, largest_cache_mask, parse_mode, select_masks').Replace('mode("fast"), Mode::Fast)', 'mode("fast"), Mode::Fast { explicit: true })').Replace('Mode::Fast,', 'Mode::Fast { explicit: false },')
                    }
                    $fixedPlacement = $fixedPlacement.Remove($m.Index,$m.Length).Insert($m.Index,$replacement)
                }
                if ($fixedPlacement -match '(?m)^<<<<<<<|^=======|^>>>>>>>' -or $fixedPlacement -match 'Mode::Fast(?!\s*\{)(?![\w])(?=\s*[,);])') { throw 'Unresolved placement logic.' }
                if ($raw1983.Contains("`r`n")) { $fixedPlacement = $fixedPlacement.Replace("`n", "`r`n") }
                [IO.File]::WriteAllText($full1983,$fixedPlacement,[Text.UTF8Encoding]::new($false))
                Invoke-Checked git @('add','--',$path1983) | Out-Host
                Write-Host 'Resolved PR #1983 placement: preserve normalized parsing and hybrid CPU masks.'
                continue
            }
            if ($blocks1983.Count -ne 1) { throw "Unexpected PR 1983 conflict count in $path1983" }
            $m1983 = $blocks1983[0]
            $ours1983 = $m1983.Groups[1].Value
            $theirs1983 = $m1983.Groups[2].Value
            if ($path1983.EndsWith('/descriptor/host.rs')) {
                if (-not ($ours1983.Contains('crate::host::retire(old);') -and $theirs1983.Contains('self.dynamic_kept.load'))) { throw 'Unexpected PR 1983 descriptor conflict' }
                # Keep release and resource removal under the same allocation lock.
                # Do not introduce the incoming unlocked retirement pass.
                $replacement1983 = $ours1983
            } elseif ($path1983.EndsWith('/lib.rs')) {
                if (-not ($ours1983.Contains('on_alt_enter') -and $theirs1983.Contains('on_background_thread'))) { throw 'Unexpected PR 1983 export conflict' }
                $replacement1983 = $ours1983.Replace('on_alt_enter,', 'on_alt_enter, on_background_thread,')
            } else {
                if (-not ($ours1983.Contains('writer().is_some_and') -and $theirs1983.Contains('crate::host::background_thread();'))) { throw 'Unexpected PR 1983 writer conflict' }
                $replacement1983 = $ours1983
            }
            $fixed1983 = $lf1983.Remove($m1983.Index, $m1983.Length).Insert($m1983.Index, $replacement1983)
            if ($path1983.EndsWith('/pipeline/blobs.rs')) {
                $writerStart1983 = $fixed1983.IndexOf('fn writer()')
                $sendStart1983 = $fixed1983.IndexOf('fn send(job: Job)', $writerStart1983)
                if ($writerStart1983 -lt 0 -or $sendStart1983 -le $writerStart1983) { throw 'Unexpected PR 1983 writer layout' }
                $writer1983 = $fixed1983.Substring($writerStart1983, $sendStart1983 - $writerStart1983)
                if (-not $writer1983.Contains('crate::host::background_thread();')) {
                    $spawn1983 = [regex]::Matches($writer1983, '(?m)\.spawn\(move \|\| \{[^\S\n]*\n([ \t]*)')
                    if ($spawn1983.Count -ne 1) { throw 'Unexpected PR 1983 writer spawn' }
                    $s1983 = $spawn1983[0]
                    $indent1983 = $s1983.Groups[1].Value
                    $fixed1983 = $fixed1983.Insert($writerStart1983 + $s1983.Index + $s1983.Length, "crate::host::background_thread();`n$indent1983")
                }
            }
            if ($fixed1983 -match '(?m)^<<<<<<<|^=======|^>>>>>>>') { throw 'Conflict markers remain in PR 1983' }
            if ($raw1983.Contains("`r`n")) { $fixed1983 = $fixed1983.Replace("`n", "`r`n") }
            [IO.File]::WriteAllText($full1983, $fixed1983, [Text.UTF8Encoding]::new($false))
            Invoke-Checked git @('add', '--', $path1983) | Out-Host
        }
        if (@(Invoke-Checked git @('ls-files', '-u')).Count -gt 0) { throw 'Unmerged PR 1983 entries remain' }
        Invoke-Checked git @('diff', '--cached', '--check') | Out-Host
        Write-Host 'Resolved PR #1983: preserve locked descriptor retirement, both host exports and budgeted background writer.'
        return $true
    }

    # Latest PR 1552: resolve only the reviewed index stages, preserving both sides' telemetry.
    if ($PrNumber -eq 1552) {
        $meterPath = 'crates/larp-gpu/src/host.rs'
        $meterConflicts = @(Invoke-Checked git @('diff','--name-only','--diff-filter=U'))
        if ($meterConflicts.Count -eq 1 -and $meterConflicts[0] -ceq $meterPath) {
            $full = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($meterPath)
            $text = [IO.File]::ReadAllText($full)
            $blocks = @(Get-LarpConflictBlocks $text)
            if ($blocks.Count -eq 1 -and $blocks[0].Groups[1].Value -cnotmatch '(?m)^\s*[^\s/]' -and
                $blocks[0].Groups[2].Value -cnotmatch '(?m)^\s*[^\s/]' -and
                $blocks[0].Groups[1].Value.Contains('runs alone in a process of its own') -and
                $blocks[0].Groups[2].Value.Contains('make_testing::counted_waits')) {
                $block = $blocks[0]
                $extra = "    /// Tests taking the pipeline wait counters also use the counted-waits lock.`n"
                $merged = $text.Remove($block.Index,$block.Length).Insert($block.Index,$block.Groups[1].Value + $extra)
                [IO.File]::WriteAllText($full,$merged,[Text.UTF8Encoding]::new($false))
                Invoke-Checked git @('add','--',$meterPath) | Out-Host
                Assert-LarpMergeResolved
                Write-Host 'Resolved #1552: joined meter test comments while preserving isolated execution and wait-statistics code.'
                return $true
            }
        }
        $expected1552 = @'
100644 38a879db7d86f45ad6c617c3799bd04fc64f4555 1	crates/larp-gpu/src/pipeline.rs
100644 31e7297b6bd467632b5575c145856e1bb9724642 2	crates/larp-gpu/src/pipeline.rs
100644 f2f89cca1402fa6c3db5c5a6367140f363721dd2 3	crates/larp-gpu/src/pipeline.rs
100644 e3c41539638be6fff1b3b93eea8964aed24456a9 1	crates/larp-gpu/src/pipeline/make.rs
100644 e4b3da497afafd1f7ee885c48ae6dfb547dd647d 2	crates/larp-gpu/src/pipeline/make.rs
100644 fdd1201b36dc563f75c080ff9d266cfe63bbfdb9 3	crates/larp-gpu/src/pipeline/make.rs
'@
        $actual1552 = @(Invoke-Checked git @('ls-files', '--unmerged')) -join "`n"
        if ($actual1552 -ceq ($expected1552 -replace "`r`n", "`n")) {
            $pattern1552 = '(?ms)^<<<<<<<[^\n]*\n(.*?)^=======[^\n]*\n(.*?)^>>>>>>>[^\n]*(?:\n|$)'
            $paths1552 = @('crates/larp-gpu/src/pipeline.rs', 'crates/larp-gpu/src/pipeline/make.rs')
            foreach ($path1552 in $paths1552) {
                $full1552 = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($path1552)
                $raw1552 = [IO.File]::ReadAllText($full1552)
                $lf1552 = $raw1552.Replace("`r`n", "`n")
                $blocks1552 = [regex]::Matches($lf1552, $pattern1552)
                $expectedCount1552 = if ($path1552.EndsWith('/make.rs')) { 5 } else { 1 }
                if ($blocks1552.Count -ne $expectedCount1552) { throw "Unexpected PR 1552 conflict count in $path1552" }
                $fixed1552 = [regex]::Replace($lf1552, $pattern1552, [System.Text.RegularExpressions.MatchEvaluator]{
                    param($m)
                    $ours = $m.Groups[1].Value
                    $theirs = $m.Groups[2].Value
                    if ($ours.Contains('pub(crate) mod pack;') -and $theirs.Contains('pub(crate) use make::SinceReport;')) {
                        return $ours + $theirs
                    }
                    if ($ours.Contains('fn blocked_ms()') -and $theirs.Contains('struct SinceReport')) {
                        # The common closing brace after the conflict closes since_report.
                        return $ours + "}`n`n" + $theirs
                    }
                    if ($ours.Contains('BLOCKED_US.fetch_add(waited.as_micros()') -and $theirs.Contains('waits().end(waited.as_micros()')) {
                        return $ours + $theirs
                    }
                    if ($ours.Contains('super::blobs::in_play(|| p.make());') -and $theirs.Contains('waits().making(true);')) {
                        return "    waits().making(true);`n" + $ours + "    waits().making(false);`n"
                    }
                    if ($ours.Contains('let whole = started.elapsed();') -and $theirs.Contains('waits().end(started.elapsed().as_micros()')) {
                        return $ours.Replace('    let waited = whole.min(left);', "    waits().end(whole.as_micros() as u64);`n    let waited = whole.min(left);")
                    }
                    throw 'Unexpected PR 1552 conflict content'
                })
                if ($fixed1552 -match '(?m)^<<<<<<<|^=======|^>>>>>>>') { throw 'Conflict markers remain in PR 1552' }
                if ($raw1552.Contains("`r`n")) { $fixed1552 = $fixed1552.Replace("`n", "`r`n") }
                [IO.File]::WriteAllText($full1552, $fixed1552, [Text.UTF8Encoding]::new($false))
                Invoke-Checked git @('add', '--', $path1552) | Out-Host
            }
            Invoke-Checked git @('diff', '--cached', '--check') | Out-Host
            Write-Host 'Resolved PR #1552: preserve shader pack, samplers, blocked time, in-play split and expanded wait telemetry.'
            return $true
        }
    }


    if ($PrNumber -eq 763) {
        $actualAudio = @(Invoke-Checked git @('ls-files','--unmerged'))
        $priorAudio = @(($resolutions[763].Index -replace "`r`n","`n") -split "`n")
        $audioPort = Join-Path $PSScriptRoot 'ports\larpcity-larp-PR763-bounded-audio-reuse.patch'
        if (($actualAudio -join "`n") -cne ($priorAudio -join "`n") -and
            (Test-LarpReviewedStage2Evolution -Expected $priorAudio -Actual $actualAudio)) {
            Write-Host 'Resolve #763 using the reviewed three-way port of the audio pools on the current bounded carry and Opus code.'
            return Invoke-LarpReviewedMergePort -Expected $actualAudio -PatchPath $audioPort -ThreeWay
        }
    }

    # PR 1108 and upstream sampler cache both add a module at the same anchor.
    # Resolve only a declaration-only conflict; leave every other conflict untouched.
    if ($PrNumber -eq 1108) {
        $paths1108 = @(Invoke-Checked git @('diff', '--name-only', '--diff-filter=U'))
        if ($paths1108.Count -eq 1 -and $paths1108[0] -ceq 'crates/larp-gpu/src/pipeline.rs') {
            $path1108 = $paths1108[0]
            $entries1108 = @(Invoke-Checked git @('ls-files', '--unmerged', '--', $path1108))
            if ($entries1108.Count -ne 3 -or $entries1108[0] -cnotmatch '^100644 [a-f0-9]{40} 1\t') { return $false }
            $full1108 = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($path1108)
            $raw1108 = [IO.File]::ReadAllText($full1108)
            $stages1108 = @(foreach ($stage in 1..3) {
                (Invoke-Checked git @('show', ":$($stage):$path1108")) -join "`n"
            })
            $reference1108 = Get-LarpGitMergeFileReference -Stages $stages1108 -Diff3
            if (-not $reference1108 -or -not (Test-LarpAdditiveConflictPreimage $raw1108 $reference1108)) { return $false }
            $fixed1108 = Merge-LarpRustModuleAdditions -Text $raw1108 -Base $stages1108[0] -CurrentModule samplers -IncomingModule pack -AfterModule make -AdditionalPrivateModule manifest
            if ($fixed1108) {
                [IO.File]::WriteAllText($full1108, $fixed1108, [Text.UTF8Encoding]::new($false))
                Write-Host 'Resolving PR #1108: retain upstream samplers and incoming shader pack.'
                Invoke-Checked git @('add', '--', $path1108) | Out-Host
                Assert-LarpMergeResolved
                return $true
            }
        }
    }

    $resolution = $resolutions[$PrNumber]
    if (-not $resolution) { return $false }

    $unmerged = @(Invoke-Checked git @('ls-files', '--unmerged'))
    if ($PrNumber -eq 1558) {
        $streamlineIndex = @'
100644 0ddf48bf0d78853ac07a6305e0d8c33fb7bba38c 1	crates/larp-gpu/src/dlss.rs
100644 ba13aa4f22c9d3de2341250dd5ed91185876db3a 2	crates/larp-gpu/src/dlss.rs
100644 572d031bafee5fc5ba7b5b8f106431cad3ee89a4 3	crates/larp-gpu/src/dlss.rs
100644 6417d14195778078ce5b96fc2efc86de9ef6ac63 1	crates/larp-gpu/src/dlssfg.rs
100644 65a484919086cb7306d790ed625afcb937492032 2	crates/larp-gpu/src/dlssfg.rs
100644 a62b85a0413f9544960a7772c0910a5dee29a7f0 3	crates/larp-gpu/src/dlssfg.rs
100644 ebe5c9e585d5724e9254980d0a8ee71c68a909c8 1	crates/larp-gpu/src/slfg.rs
100644 456dd2846d6e58c8e4fd83ee7b70671c9236737b 2	crates/larp-gpu/src/slfg.rs
100644 ed152a18a1cf13350d5bcece487a7795861f1350 3	crates/larp-gpu/src/slfg.rs
'@
        if (($unmerged -join "`n") -ceq ($streamlineIndex -replace '\r\n', "`n")) {
            $resolution = @{
                Index = $streamlineIndex
                Patch = [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'ports\PR1558-streamline-projection-resolution.patch')).TrimEnd()
                Reason = 'Combine #590 projection validation and tag resets with #1558 handoff, reactive mask and opt-in title camera.'
            }
        }
    }
    $expectedSourceIndex = @(($resolution.Index -replace "`r`n", "`n") -split "`n" | Where-Object {
        -not (Test-LarpDocumentationPath (($_ -split "`t", 2)[1]))
    })
    # PR 1074: the reviewed 018661f5 baseline retains all patch contexts.
    # Its additional leave-out regression tests must remain untouched.
    if ($PrNumber -eq 1074) {
        $latest1074 = @'
100644 e3c41539638be6fff1b3b93eea8964aed24456a9 1	crates/larp-gpu/src/pipeline/make.rs
100644 d6e4a39da2a74220fb09ab202271217e24032951 2	crates/larp-gpu/src/pipeline/make.rs
100644 6c4bd21e9054c290d427f6d0d42baf04b190f9aa 3	crates/larp-gpu/src/pipeline/make.rs
'@
        if (($unmerged -join "`n") -ceq ($latest1074 -replace "`r`n", "`n")) {
            $expectedSourceIndex = @(($latest1074 -replace "`r`n", "`n") -split "`n")
        }
    }
    if (($unmerged -join "`n") -cne ($expectedSourceIndex -join "`n")) {
        if (-not (Test-LarpContextResolution -PrNumber $PrNumber -Rule $resolution -Expected $expectedSourceIndex -Actual $unmerged)) { return $false }
        Write-Host "PR #${PrNumber}: reviewed incoming/base unchanged; full source patch context verified."
    }
    $paths = @($unmerged | ForEach-Object { ($_ -split "`t", 2)[1] } | Select-Object -Unique)
    Write-Host "Resolving PR #$PrNumber. $($resolution.Reason)"
    $side = '--ours'
    if ($resolution.UseIncoming) { $side = '--theirs' }
    Invoke-Checked git (@('checkout', $side, '--') + $paths) | Out-Host
    Invoke-Checked git (@('add', '--') + $paths) | Out-Host
    if (-not $resolution.Patch) { return $true }

    $patchFile = [System.IO.Path]::GetTempFileName()
    try {
        $patch = ($resolution.Patch -replace "`r`n", "`n") + "`n"
        [System.IO.File]::WriteAllText($patchFile, $patch, [System.Text.UTF8Encoding]::new($false))
        # Reviewed docs were handled independently; do not reapply them as source hunks.
        $docExcludes = @([regex]::Matches($patch, '(?m)^diff --git a/(.+?) b/(.+?)$') | ForEach-Object {
            $path = $_.Groups[2].Value
            if (Test-LarpDocumentationPath $path) { "--exclude=$path" }
        })
        Invoke-Checked git (@('apply', '--cached', '--check', '--whitespace=nowarn') + $docExcludes + @($patchFile)) | Out-Host
        Invoke-Checked git (@('apply', '--cached', '--whitespace=nowarn') + $docExcludes + @($patchFile)) | Out-Host
        Invoke-Checked git (@('restore', '--worktree', '--') + $paths) | Out-Host
        Invoke-Checked git @('diff', '--cached', '--check') | Out-Host
        if (@(Invoke-Checked git @('ls-files', '--unmerged')).Count -gt 0) { throw 'Unmerged source entries remain.' }
    } finally {
        Remove-Item -LiteralPath $patchFile -ErrorAction SilentlyContinue
    }
    return $true
}

# Targeted ports of the two DILIH commits. Never replace the existing PR-modified files wholesale.
function Edit-LarpSource {
    param([string]$Path, [string]$Old, [string]$New)
    $full = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)
    $original = [IO.File]::ReadAllText($full)
    $lf = $original.Replace("`r`n", "`n")
    $oldLf = $Old.Replace("`r`n", "`n")
    $newLf = $New.Replace("`r`n", "`n")
    $at = $lf.IndexOf($oldLf, [StringComparison]::Ordinal)
    if ($at -lt 0 -or $at -ne $lf.LastIndexOf($oldLf, [StringComparison]::Ordinal)) {
        throw "Port anchor missing or ambiguous in $Path; refusing to overwrite unrelated changes. Anchor: $Old"
    }
    $lf = $lf.Substring(0, $at) + $newLf + $lf.Substring($at + $oldLf.Length)
    if ($original.Contains("`r`n")) { $lf = $lf.Replace("`n", "`r`n") }
    [IO.File]::WriteAllText($full, $lf, [Text.UTF8Encoding]::new($false))
    Invoke-Checked git @('add', '--', $Path) | Out-Host
}

function Add-LarpSource {
    param([string]$Path, [string]$Text)
    $full = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)
    $original = [IO.File]::ReadAllText($full)
    $lf = $original.Replace("`r`n", "`n").TrimEnd("`n") + "`n`n" + $Text.Replace("`r`n", "`n").TrimEnd("`n") + "`n"
    if ($original.Contains("`r`n")) { $lf = $lf.Replace("`n", "`r`n") }
    [IO.File]::WriteAllText($full, $lf, [Text.UTF8Encoding]::new($false))
    Invoke-Checked git @('add', '--', $Path) | Out-Host
}

function Invoke-LarpMaintenanceSourceUpdates {
    param([string[]]$GitIdentity, [string]$MigrationRoot, $Audit)
    Enter-LarpBuildStage 'Refresh runtime environment and overlay test helpers'
    $source = 'crates/larp-gpu/src/overlay/painted.rs'
    $tests = Get-Content -LiteralPath $source -Raw
    foreach ($signature in @('fn sample(w: u32, h: u32) -> Snapshot {', 'fn sample_extra() -> medium::Extra {')) {
        if ($tests.Contains("    pub(crate) $signature")) {
            Edit-LarpSource $source "    pub(crate) $signature" "    $signature"
        }
    }
    # #432 adds this module on older bases. Newer main requires all shader
    # sources to be registered in the translator cache identity.
    $shaderInventory = 'crates/larp-shader/src/lib.rs'
    $irTests = '        include_str!("ir/tests.rs"),'
    if ((Test-Path -LiteralPath 'crates/larp-shader/tests/sources.rs') -and
        (Test-Path -LiteralPath 'crates/larp-shader/src/ir/tests.rs') -and
        -not (Get-Content -LiteralPath $shaderInventory -Raw).Contains($irTests)) {
        $irEntry = '        include_str!("ir.rs"),'
        Edit-LarpSource $shaderInventory $irEntry ($irEntry + "`n" + $irTests)
        Write-Host 'Registered the #432 IR test module in the shader cache source inventory.'
    }
    $doc = 'docs/environment-variables.md'
    $heading = '## Custom runtime environment variables'
    $reference = ([IO.File]::ReadAllText((Join-Path $MigrationRoot 'Environment-Variables.md')) -replace '\r\n', "`n").TrimEnd()
    $appendix = $reference.Replace('# Custom runtime environment variables', $heading)
    if (@($Audit.integrations | Where-Object { $_.id -ceq 'upstream-pr-1959' -and $_.action -ceq 'remove-approved' }).Count) {
        $appendix = $appendix -creplace '(?m)^\| `LARP_(ASYNC_SUBMIT|EARLY_COPY_FLUSH)`[^\n]*\n', ''
    }
    if ('fork-ccc884247e53dfd8da05744179a3b740f9712802' -cin $Audit.integrations.id) {
        $runtime = [IO.File]::ReadAllText((Join-Path $MigrationRoot 'Runtime-Configuration.md')).Replace("`r`n", "`n")
        $newControls = [regex]::Match($runtime, '(?ms)^## DILIH 1\.2\.4 and NVIDIA shader controls\n.*?(?=^## |\z)')
        if (-not $newControls.Success) { throw 'Missing DILIH 1.2.4 runtime documentation.' }
        $appendix += "`n`n" + $newControls.Value.TrimEnd()
    }
    $current = (Get-Content -LiteralPath $doc -Raw).Replace("`r`n","`n")
    if (-not $current.Contains($heading)) {
        $fullDoc = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($doc)
        [IO.File]::WriteAllText($fullDoc, ($current.TrimEnd("`n") + "`n`n" + $appendix + "`n"), [Text.UTF8Encoding]::new($false))
        Invoke-Checked git @('add','--',$doc) | Out-Host
    }
    elseif (-not $current.Contains($appendix)) { throw 'Existing custom runtime environment appendix requires review.' }
    if (Invoke-Checked git @('diff','--cached','--name-only')) {
        Assert-LarpMergeResolved
        Invoke-Checked git ($GitIdentity + @('commit','-m','Refresh custom environment documentation and test helper visibility')) | Out-Host
    }
}

function Apply-LarpTexturePort {
    param([string]$Commit)
    # Use the exact pinned fork diff for the texture implementation, its tests, the host drain,
    # and the new cullfirst module. Exclude the one hunk touching #1534's scratch-buffer code.
    $paths = @(
        'crates/larp-gpu/src/cullfirst.rs',
        'crates/larp-gpu/src/host.rs',
        'crates/larp-gpu/src/lib.rs',
        'crates/larp-gpu/src/texevents.rs',
        'crates/larp-gpu/src/texlevels.rs',
        'crates/larp-gpu/src/texture.rs'
    )
    $diff = (Invoke-Checked git (@('diff', '--no-ext-diff', '--no-color', '--full-index', '--binary', "${Commit}^", $Commit, '--') + $paths)) -join "`n"
    $diff += "`n"
    # Match a complete hunk, including its context. Keep all other hunks byte-for-byte.
    $pattern = '(?ms)^@@ [^\n]*\n(?:(?!^@@ |^diff --git )[^\n]*\n)*'
    $hunks = @([regex]::Matches($diff, $pattern) | Where-Object {
        $_.Value.Contains('fn with_runs<R>') -and $_.Value.Contains('let mut missing = 0;')
    })
    if ($hunks.Count -ne 1) { throw 'Unexpected texture patch layout; expected exactly one with_runs hunk.' }
    $diff = $diff.Remove($hunks[0].Index, $hunks[0].Length)
    $tmp = [IO.Path]::GetTempFileName()
    try {
        [IO.File]::WriteAllText($tmp, $diff, [Text.UTF8Encoding]::new($false))
        Invoke-Checked git @('apply', '--cached', '--check', '-C1', '--whitespace=nowarn', $tmp) | Out-Host
        Invoke-Checked git @('apply', '--cached', '-C1', '--whitespace=nowarn', $tmp) | Out-Host
        Invoke-Checked git (@('restore', '--worktree', '--') + $paths) | Out-Host
    } finally { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue }

    $tex = 'crates/larp-gpu/src/texevents.rs'
    # A separate comment hunk can already have been applied by git.
    # The operational edits are independent of prose; restrict them to with_runs.
    $texPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($tex)
    $texRaw = [IO.File]::ReadAllText($texPath)
    $texLf = $texRaw.Replace("`r`n", "`n")
    $runPattern = '(?ms)^fn with_runs<R>\([^\n]*\n.*?^\}'
    $runMatches = [regex]::Matches($texLf, $runPattern)
    if ($runMatches.Count -ne 1) { throw 'Expected exactly one with_runs function' }
    $run = $runMatches[0].Value
    $updated = $run
    $attribute = '        #[cfg_attr(not(feature = "diagnostics"), allow(unused_mut))]' + "`n"
    if ($updated.Contains($attribute)) { $updated = $updated.Replace($attribute, '') }
    $oldMissing = @'
                #[cfg(feature = "diagnostics")]
                {
                    missing += (len as u64).saturating_sub(crate::texture::mapped_bytes(from as *const u8, len));
                }
'@
    $newMissing = @'
                if cfg!(feature = "diagnostics") || filled_on() {
                    missing += (len as u64).saturating_sub(crate::texture::mapped_bytes(from as *const u8, len));
                }
'@
    $oldMissing = $oldMissing.Replace("`r`n", "`n")
    $newMissing = $newMissing.Replace("`r`n", "`n")
    if ($updated.Contains($oldMissing)) { $updated = $updated.Replace($oldMissing, $newMissing) }
    if (-not $updated.Contains($newMissing) -or -not $updated.Contains('let mut missing = 0;') -or
        -not $updated.Contains('shrink_read_scratch(&mut read)') -or -not $updated.Contains('MAX_RETAINED_READ')) {
        throw 'The filled-level read accounting or PR 1534 scratch-buffer invariant is missing'
    }
    if ($updated -cne $run) { Edit-LarpSource $tex $run $updated }
    # Use existing containers rather than add fields to every Shader constructor (#1108).
    $old = @'
    if hashes.is_empty() {
        return None;
    }
    shaders
'@
    $new = @'
    if hashes.is_empty() {
        return None;
    }
    if crate::cullfirst::on() && shaders.iter().any(|s| crate::cullfirst::of_container(s.stage, &s.container)) {
        return None;
    }
    shaders
'@
    Edit-LarpSource 'crates/larp-gpu/src/pipeline.rs' $old $new
    # Critical culling chains bypass the budget entirely. Keep all existing branches for other pipelines.
    $old = @'
        start(p, REQUESTED);
        match budgeted_wait(
'@
    $new = @'
        start(p, REQUESTED);
        if crate::cullfirst::on() && p.shaders.iter().any(|s| crate::cullfirst::of_container(s.stage, &s.container)) {
            wait_for(p, frame);
            return p.made.get()?.as_ref();
        }
        match budgeted_wait(
'@
    Edit-LarpSource 'crates/larp-gpu/src/pipeline/make.rs' $old $new
    # The PR #1534 retained-scratch cap must still be present after the port.
    $texText = [IO.File]::ReadAllText($ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($tex))
    foreach ($marker in @('MAX_RETAINED_READ', 'shrink_read_scratch(&mut read)', 'filled_watch()', 'q.remakes')) {
        if (-not $texText.Contains($marker)) { throw "Missing texture invariant: $marker" }
    }
}

function Apply-LarpPrecompilePort {
    $app = 'apps/larp/src/main.rs'
    Edit-LarpSource $app "mod pieces;`nmod run;" "mod pieces;`nmod precompile;`nmod run;"
    $old = @'
    /// Show the paths the environment gives (`LARP_GAME_DIR`,
'@
    $new = @'
    /// Compile the shaders and recorded pipelines into the game caches before play.
    Precompile {
        /// Files or folders containing shader containers; omit for recorded pipelines only.
        paths: Vec<PathBuf>,
        /// Only previously drawn graphics, their recorded quad variants, and compute pipelines.
        #[arg(long)]
        used_only: bool,
        /// Return immediately when the completion stamp matches.
        #[arg(long)]
        if_needed: bool,
        /// Number of workers (1-64).
        #[arg(long, value_parser = clap::value_parser!(u16).range(1..=64))]
        jobs: Option<u16>,
    },
    /// Show the paths the environment gives (`LARP_GAME_DIR`,
'@
    Edit-LarpSource $app $old $new
    Edit-LarpSource $app '        Command::Config => show_config(),' @'
        Command::Precompile { paths, used_only, if_needed, jobs } => {
            precompile::run(paths, used_only, if_needed, jobs.map(usize::from))
        }
        Command::Config => show_config(),
'@
    Edit-LarpSource 'apps/larp/src/run.rs' 'fn pipelines_dir(cfg: &larp_core::Config, settings: &Path)' 'pub(crate) fn pipelines_dir(cfg: &larp_core::Config, settings: &Path)'
    Edit-LarpSource 'crates/larp-gpu/src/pipeline.rs' 'mod make;' "mod make;`npub mod precompile;"
    Edit-LarpSource 'crates/larp-hle/src/modules/d3d12x.rs' 'pub use larp_gpu::shader_replace;' "pub use larp_gpu::shader_replace;`npub use larp_gpu::pipeline::precompile;"
    Edit-LarpSource 'crates/larp-gpu/src/pipeline/make.rs' 'fn left_out(shaders: &[Arc<Shader>])' 'pub(super) fn left_out(shaders: &[Arc<Shader>])'
    Add-LarpSource 'crates/larp-gpu/src/shader_cache.rs' @'
/// Translation cache identity for the offline precompiler.
pub(crate) fn key_hex() -> String {
    build().iter().map(|b| format!("{b:02x}")).collect()
}
'@
    # Offline workers synchronously persist their blobs, serialized at the file writer.
    # Preserve the gameplay writer selected by the audit. Offline writes are
    # serialized separately for both historical and current source stacks.
    $blobs = 'crates/larp-gpu/src/pipeline/blobs.rs'
    $blobSource = Get-Content -LiteralPath $blobs -Raw
    $budgetedWriter = $blobSource.Contains('keep_with_sender(store, BudgetRef::Static(&WRITER_BUDGET), writer(), name, blob, replace);')
    if (-not $budgetedWriter -and -not $blobSource.Contains('if !send(Job::Entry {')) { throw 'Unexpected pipeline blob writer API.' }
    $old = 'fn keep(store: &Store, name: &str, blob: Arc<[u8]>, replace: bool) {'
    $new = @'
fn keep(store: &Store, name: &str, blob: Arc<[u8]>, replace: bool) {
    if PRECOMPILE.load(Relaxed) {
        if let Some(dir) = &store.entries {
            let _guard = PRECOMPILE_WRITER.lock().unwrap_or_else(|e| e.into_inner());
            write(dir, name, &blob, replace);
            return;
        }
    }
'@
    Edit-LarpSource $blobs $old $new
    $precompileHelpers = @'
static PRECOMPILE: std::sync::atomic::AtomicBool = std::sync::atomic::AtomicBool::new(false);
static PRECOMPILE_WRITER: Mutex<()> = Mutex::new(());

pub(super) fn precompile_mode(on: bool) { PRECOMPILE.store(on, Relaxed); }

pub(super) fn precompile_folder() -> Option<PathBuf> { store()?.entries.clone() }

pub(super) fn precompile_failures() -> u64 {
    COUNTS.write_failed.load(Relaxed) + COUNTS.blob_failed.load(Relaxed)COUNT_DROPPED
}

pub(super) fn precompile_flush(limit: Duration) -> bool {
    let began = Instant::now();
    while COUNTS.queue.load(Relaxed) > 0 && began.elapsed() < limit {
        std::thread::sleep(Duration::from_millis(20));
    }
    COUNTS.queue.load(Relaxed) == 0
}
'@
    $droppedFailures = if ($budgetedWriter) { ' + COUNTS.dropped.load(Relaxed)' } else { '' }
    Add-LarpSource $blobs $precompileHelpers.Replace('COUNT_DROPPED', $droppedFailures)
    $modules = @{
        'apps/larp/src/precompile.rs' = 'larp-precompile-app.rs'
        'crates/larp-gpu/src/pipeline/precompile.rs' = 'larp-precompile-gpu.rs'
    }
    foreach ($path in $modules.Keys) {
        if (Test-Path -LiteralPath $path) { throw "Unexpected existing module: $path" }
        Copy-Item -LiteralPath (Join-Path $PSScriptRoot $modules[$path]) -Destination $path
        Invoke-Checked git @('add', '--', $path) | Out-Host
    }
}


function Invoke-InstalledPrecompile {
    param([string]$Exe, [string]$Root, [int]$Jobs)
    $help = @(& $Exe --help)
    if ($LASTEXITCODE -ne 0) { throw 'Could not inspect installed larp CLI.' }
    if (-not ($help -match '^\s+precompile\s')) {
        Write-Host 'Offline precompile command unavailable; skipping.'
        return
    }
    if (Get-Process -Name 'larp' -ErrorAction SilentlyContinue) {
        throw 'Close LARP before offline precompile.'
    }
    $gameFile = Join-Path $Root 'game-dir.txt'
    if (-not (Test-Path -LiteralPath $gameFile -PathType Leaf)) { throw "Missing $gameFile" }
    $titleDir = (Get-Content -LiteralPath $gameFile -Encoding UTF8 -TotalCount 1).Trim()
    if (-not (Test-Path -LiteralPath (Join-Path $titleDir 'game_scarlett_master.exe') -PathType Leaf)) {
        throw "Invalid game directory in $gameFile"
    }
    $archives = @(Get-ChildItem -LiteralPath $titleDir -Recurse -File -Filter 'shaders.rpf' -ErrorAction Stop)
    if ($archives.Count -eq 0) { Write-Warning 'No shaders.rpf found; precompiling recorded pipelines only.' }
    $saved = @{}
    foreach ($entry in Get-ChildItem env:LARP_*) { $saved[$entry.Name] = $entry.Value }
    Push-Location -LiteralPath $Root
    try {
        # Use the normal launcher cache/model paths without executing launch.ps1.
        Get-ChildItem env:LARP_* | ForEach-Object { Remove-Item "env:$($_.Name)" }
        $env:LARP_GAME_DIR = $titleDir
        $env:LARP_CACHE_DIR = Join-Path $Root 'cache'
        $env:LARP_DATA_DIR = Join-Path $Root 'data'
        $env:LARP_DLSS_PATH = Join-Path (Split-Path -Parent $Exe) 'dlss'
        $env:LARP_FSR_PATH = Join-Path (Split-Path -Parent $Exe) 'fsr'
        if ($saved.ContainsKey('LARP_PIPELINE_CACHE_DIR')) {
            $env:LARP_PIPELINE_CACHE_DIR = $saved['LARP_PIPELINE_CACHE_DIR']
        }
        $logDir = Join-Path $Root 'logs'
        New-Item -ItemType Directory -Force -Path $logDir | Out-Null
        $log = Join-Path $logDir 'precompile.log'
        $arguments = @('precompile', '--if-needed', '--jobs', "$Jobs")
        $arguments += @($archives | ForEach-Object { $_.FullName })
        Write-Host "Offline shader/pipeline precompile ($Jobs workers); log: $log"
        $previous = $ErrorActionPreference
        try {
            $ErrorActionPreference = 'Continue'
            Invoke-LarpLoggedCommand $Exe $arguments 2>&1 | ForEach-Object { "$_" } | Tee-Object -LiteralPath $log
            $code = $LASTEXITCODE
        } finally { $ErrorActionPreference = $previous }
        if ($code -ne 0) { throw "Offline precompile exited $code. See $log" }
        if (Select-String -LiteralPath $log -Pattern 'precompile: incomplete|precompile: no selected pipeline recipes' -Quiet) {
            Write-Warning "Offline precompile incomplete or catalog empty. See $log; rerun after gameplay creates recipes."
        } else { Write-Host 'Offline precompile finished. See summary for compiled/cached/failed counts.' }
    } finally {
        Get-ChildItem env:LARP_* | ForEach-Object { Remove-Item "env:$($_.Name)" }
        foreach ($name in $saved.Keys) { [Environment]::SetEnvironmentVariable($name, $saved[$name], 'Process') }
        Pop-Location
    }
}

function Assert-StrippedWindowsExe {
    param([string]$Path, [switch]$RemoveCodeView)

    $access = [System.IO.FileAccess]::Read
    if ($RemoveCodeView) { $access = [System.IO.FileAccess]::ReadWrite }
    $stream = [System.IO.File]::Open($Path, [System.IO.FileMode]::Open, $access, [System.IO.FileShare]::Read)
    $reader = [System.IO.BinaryReader]::new($stream)
    try {
        $file = $reader.BaseStream
        if ($reader.ReadUInt16() -ne 0x5A4D) { throw "Missing DOS header in $Path." }
        $file.Position = 0x3c
        $peOffset = $reader.ReadUInt32()
        $file.Position = $peOffset
        if ($reader.ReadUInt32() -ne 0x4550 -or $reader.ReadUInt16() -ne 0x8664) {
            throw "Expected a Windows x64 PE executable at $Path."
        }
        $sectionCount = $reader.ReadUInt16()
        $file.Position = $peOffset + 12
        if ($reader.ReadUInt32() -ne 0 -or $reader.ReadUInt32() -ne 0) {
            throw "The executable contains a COFF symbol table: $Path."
        }
        $optionalHeaderSize = $reader.ReadUInt16()
        $optionalHeader = $peOffset + 24
        $file.Position = $optionalHeader
        if ($optionalHeaderSize -lt 112 -or $reader.ReadUInt16() -ne 0x20b) {
            throw "Invalid PE32+ optional header in $Path."
        }

        $file.Position = $optionalHeader + 108
        if ($reader.ReadUInt32() -le 6) { return }
        if ($optionalHeaderSize -lt 168) { throw "Truncated PE debug directory entry in $Path." }
        $file.Position = $optionalHeader + 160
        $debugRva = $reader.ReadUInt32()
        $debugSize = $reader.ReadUInt32()
        if ($debugRva -eq 0 -and $debugSize -eq 0) { return }
        if ($debugRva -eq 0 -or $debugSize -eq 0 -or ($debugSize % 28) -ne 0) {
            throw "Invalid PE debug directory in $Path."
        }

        $sections = @(
            for ($i = 0; $i -lt $sectionCount; $i++) {
                $file.Position = $optionalHeader + $optionalHeaderSize + (40 * $i) + 12
                [pscustomobject]@{
                    Rva = [long]$reader.ReadUInt32()
                    Size = [long]$reader.ReadUInt32()
                    Offset = [long]$reader.ReadUInt32()
                }
            }
        )
        $debugSection = $sections | Where-Object {
            $debugRva -ge $_.Rva -and ($debugRva + [long]$debugSize) -le ($_.Rva + $_.Size)
        } | Select-Object -First 1
        if (-not $debugSection) { throw "Could not map the PE debug directory in $Path." }
        $debugOffset = $debugSection.Offset + ($debugRva - $debugSection.Rva)
        $debugEnd = $debugOffset + $debugSize
        if ($debugEnd -gt $file.Length) { throw "Truncated PE debug directory in $Path." }

        $codeViewRecords = @(
            for ($entry = $debugOffset; $entry -lt $debugEnd; $entry += 28) {
                $file.Position = $entry + 12
                $kind = $reader.ReadUInt32()
                # These entries are empty or carry linker metadata.
                if ($kind -in 0, 12, 13, 14, 16, 20) { continue }
                if ($kind -ne 2 -or -not $RemoveCodeView) {
                    throw "The executable contains PE debug data (type $kind): $Path."
                }

                $size = [long]$reader.ReadUInt32()
                $rva = [long]$reader.ReadUInt32()
                $offset = [long]$reader.ReadUInt32()
                $end = $offset + $size
                $section = $sections | Where-Object {
                    $offset -ge $_.Offset -and $end -le ($_.Offset + $_.Size) -and
                        $rva -eq ($_.Rva + $offset - $_.Offset)
                } | Select-Object -First 1
                if (-not $section -or $size -lt 16 -or $end -gt $file.Length -or
                    ($offset -lt $debugEnd -and $end -gt $debugOffset)) {
                    throw "Invalid CodeView record in $Path."
                }
                $file.Position = $offset
                $signature = $reader.ReadUInt32()
                # MSVC CodeView records store a PDB reference (RSDS or NB10).
                if ($signature -notin 0x53445352, 0x3031424e) {
                    throw "Unrecognized CodeView record in $Path."
                }
                [pscustomobject]@{ Entry = $entry; Offset = $offset; Size = $size }
            }
        )
        if ($codeViewRecords.Count -eq 0) { return }

        # The certificate table uses a file offset. Never rewrite a signed image.
        $file.Position = $optionalHeader + 144
        if ($reader.ReadUInt32() -ne 0 -or $reader.ReadUInt32() -ne 0) {
            throw "Cannot remove CodeView records from a signed executable: $Path."
        }
        $zeros = [byte[]]::new(4096)
        foreach ($record in $codeViewRecords) {
            $file.Position = $record.Entry
            $file.Write($zeros, 0, 28)
            $file.Position = $record.Offset
            for ($remaining = $record.Size; $remaining -gt 0; $remaining -= $length) {
                $length = [int][Math]::Min($remaining, $zeros.Length)
                $file.Write($zeros, 0, $length)
            }
        }
        # Clear the obsolete checksum. It is optional for this unsigned user-mode executable.
        $file.Position = $optionalHeader + 64
        $file.Write($zeros, 0, 4)
        Write-Host "Removed $($codeViewRecords.Count) residual CodeView PDB reference(s) from the release copy."
    } finally {
        $reader.Dispose()
    }
}

if ($PatchOnly -and ($BuildOnly -or $RunTests)) {
    throw '-PatchOnly cannot be combined with -BuildOnly or -RunTests.'
}
if ($AuditOnly -and ($BuildOnly -or $RunTests -or $PatchOnly -or $AuditReview)) { throw 'Run -AuditOnly before selecting build or review options.' }
Enter-LarpBuildStage 'Run resolver regression fixtures'
& (Join-Path $PSScriptRoot 'resolver\Test-ConflictHandlers.ps1')
$rrPatchPath = Join-Path $PSScriptRoot 'RicerBoy-DropItLikeItsHot-commit-5e7292bb73a159731933d811bf557787719bd534.patch'
if (-not (Test-Path -LiteralPath $rrPatchPath -PathType Leaf)) {
    throw "Save RicerBoy-DropItLikeItsHot-commit-5e7292bb73a159731933d811bf557787719bd534.patch beside this updater. Expected it at $rrPatchPath."
}

foreach ($supportFile in @('larp-precompile-app.rs', 'larp-precompile-gpu.rs')) {
    if (-not (Test-Path -LiteralPath (Join-Path $PSScriptRoot $supportFile) -PathType Leaf)) {
        throw "Missing port module: $supportFile. Extract the complete updater package."
    }
}

$requiredCommands = @('git')
if (-not ($PatchOnly -or $AuditOnly)) { $requiredCommands += 'cargo' }
foreach ($command in $requiredCommands) {
    if (-not (Get-Command -Name $command -CommandType Application -ErrorAction SilentlyContinue)) {
        throw "Cannot find $command. Run from Developer PowerShell for VS 2022 with Git and Rust available."
    }
}

if ([string]::IsNullOrWhiteSpace($GameRoot)) {
    $GameRoot = 'D:\Games\Grand Theft Auto VI\CNF-Larp'
}
if ([string]::IsNullOrWhiteSpace($SourceRoot)) {
    $SourceRoot = 'D:\work\larp-updater-source-custom\build'
}
Write-Host "Source checkout: $SourceRoot"
if (-not ($PatchOnly -or $BuildOnly -or $AuditOnly)) {
    $GameRoot = (Resolve-Path -LiteralPath $GameRoot).ProviderPath
    $installedExe = Join-Path $GameRoot 'bin\larp.exe'
    if (-not (Test-Path -LiteralPath $installedExe -PathType Leaf) -or
        -not (Test-Path -LiteralPath (Join-Path $GameRoot 'bin\shader-replace') -PathType Container)) {
        throw "Expected an existing LARP runtime with bin\larp.exe and bin\shader-replace under $GameRoot."
    }
}

$SourceRoot = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($SourceRoot)
$lock = $null

try {
    Enter-LarpBuildStage 'Prepare source checkout'
    $logRoot = Get-LarpLogRoot
    if ($SourceRoot.TrimEnd('\', '/') -ieq (Split-Path -Parent $logRoot) -and
        -not (Test-Path -LiteralPath (Join-Path $SourceRoot '.git')) -and
        -not @(Get-ChildItem -LiteralPath $SourceRoot -Force | Where-Object { $_.FullName -ine $logRoot }).Count) {
        # The log already exists on the first run. Initialize this log-only
        # directory and let the normal pinned fetch populate its source refs.
        Invoke-Checked git @('-C', $SourceRoot, 'init', '--initial-branch=main')
        Set-LarpLogExclusions $logRoot
        Invoke-Checked git @('-C', $SourceRoot, 'remote', 'add', 'origin', $repository)
    } elseif (-not (Test-Path -LiteralPath $SourceRoot)) {
        New-Item -ItemType Directory -Path (Split-Path -Parent $SourceRoot) -Force | Out-Null
        # Initialize rather than clone, so a missing upstream can use the pinned bundle.
        Invoke-Checked git @('init','--initial-branch=main',$SourceRoot)
        Invoke-Checked git @('-C',$SourceRoot,'remote','add','origin',$repository)
    }
    if (-not (Test-Path -LiteralPath (Join-Path $SourceRoot '.git'))) {
        throw "The source path already exists and is not a Git checkout. Choose a fresh -SourceRoot."
    }

    Enter-LarpBuildStage 'Verify source checkout'
    Push-Location -LiteralPath $SourceRoot
    try {
        $origin = Invoke-Checked git @('remote', 'get-url', 'origin')
        if ($origin -notin @($repository, $legacyRepository)) {
            throw "Unexpected Git origin in $SourceRoot ($origin). Choose a fresh -SourceRoot."
        }
        if (Invoke-Checked git @('status', '--porcelain')) {
            throw "There are local changes in $SourceRoot. Use a clean checkout or a fresh -SourceRoot."
        }

        Enter-LarpBuildStage 'Resolve pinned input revisions'
        $attemptFile = Join-Path $SourceRoot '.git\larp-build-attempt.json'
        $reviewedExtraForkPrs = @{ 197 = 'f61a37457a3fa3777116da026d520c2f98a3f360'; 108 = 'd5c3a192b7ebe4310fbd692a92304dd2d1267daa' }
        $extraForkPrs = @{}
        $historicalExtraForkCommits = @('c1b903f36dedec2bd14ef5f8d8454bbbc4148a52', '96212805248c2b83531fc4c0b1dab54c24e73082')
        $preDecember8ExtraForkCommits = $historicalExtraForkCommits + @($larpDilih123Groups | ForEach-Object commits)
        $previousWeatherExtraForkCommits = $preDecember8ExtraForkCommits + @($larpDilih124Groups | ForEach-Object commits)
        $weatherCommit = '7aebac1c7f7fbd4c235d8017f19ff39de4b8dbf4'
        $extraForkCommits = $previousWeatherExtraForkCommits + @($weatherCommit)
        $presentWait = '3b4136473fefc56d970925933cd05fd0143bcad8'
        if ($Resume) {
            $attempt = Read-LarpBuildAttempt -Path $attemptFile -PrNumbers ($prNumbers + $performancePrs) -HistoricalPrNumbers ($historicalOriginalPrs + $historicalPerformancePrs) -PreviousPrNumbers ($historicalOriginalPrs + $historicalPerformancePrs + $previousPerformancePrs) -PreDecember8PrNumbers ($historicalOriginalPrs + $historicalPerformancePrs + $preDecember8PerformancePrs) -PreviousValidatedPrNumbers ($historicalOriginalPrs + $historicalPerformancePrs + $previousValidatedPerformancePrs) -PreviousHeapPrNumbers ($historicalOriginalPrs + $historicalPerformancePrs + $previousValidatedPerformancePrs + $previousHeapPerformancePrs) -PreviousReviewPrNumbers ($historicalOriginalPrs + $historicalPerformancePrs + $previousValidatedPerformancePrs + $previousReviewPerformancePrs) -PreviousAudioPrNumbers ($previousPipelineOriginalPrs + $historicalPerformancePrs + $previousValidatedPerformancePrs + $previousReviewPerformancePrs) -PreviousPipelinePrNumbers ($previousPipelineOriginalPrs + $historicalPerformancePrs + $previousValidatedPerformancePrs + $previousNo3090PerformancePrs) -PreviousShadowAtlasPrNumbers ($prNumbers + $historicalPerformancePrs + $previousValidatedPerformancePrs + $previousShadowAtlasPerformancePrs) -PreviousFogBoundsPrNumbers ($prNumbers + $historicalPerformancePrs + $previousValidatedPerformancePrs + $previousFogBoundsPerformancePrs) -DilihCommits $dilihCommits -ExtraForkPrs $reviewedExtraForkPrs -ExtraForkCommits $extraForkCommits -HistoricalExtraForkCommits $historicalExtraForkCommits -PreDecember8ExtraForkCommits $preDecember8ExtraForkCommits -PreviousWeatherExtraForkCommits $previousWeatherExtraForkCommits -ApprovedPresentWait $presentWait -MigrationRoot $PSScriptRoot -SourceRoot $SourceRoot
            if ($FrozenInputs) { Assert-LarpFrozenAttempt $attempt $FrozenInputs }
            $extraForkCommits = @($attempt.extra)
            if ($attempt.prs.number -contains 763) { $prNumbers = $historicalOriginalPrs }
            elseif ($attempt.prs.number -contains 1074) { $prNumbers = $previousPipelineOriginalPrs }
            $performancePrs = @($attempt.prs.number | Where-Object { $_ -notin $prNumbers })
            # Preserve late application order for a historical attempt that included #3090.
            if ($performancePrs -contains 3090) { $latestPerformancePrs = $previousReviewPerformancePrs }
            foreach ($pr in $attempt.fork_prs) { $extraForkPrs[[int]$pr.number] = $pr.commit }
            $mainCommit = $attempt.main
            $fork205Head = $attempt.fork205
            Write-Host "Resuming locked attempt $($attempt.id) at $mainCommit"
        } else {
            # Validate the fallback identity before any refs can be recovered.
            $recoveryManifestPath = if ($FrozenInputs) { $FrozenInputs } else { Join-Path $PSScriptRoot 'frozen-inputs.json' }
            $recoveryManifest = Get-Content -LiteralPath $recoveryManifestPath -Raw | ConvertFrom-Json
            $inputSource = 'online'
            # Fetch main and every PR together so a failed fetch cannot mix generations.
            $refspecs = @("+refs/heads/main:${mainRef}")
            if ($FrozenInputs) {
                $frozen = Get-Content -LiteralPath $FrozenInputs -Raw | ConvertFrom-Json
                if ($frozen.schema -ne 1 -or $frozen.main -cnotmatch '^[0-9a-f]{40}$') { throw 'Invalid frozen input manifest.' }
                # Pin the reviewed upstream SHA even if main has advanced.
                $refspecs = @("+$($frozen.main):${mainRef}")
            }
            $refspecs += foreach ($prNumber in ($prNumbers + $performancePrs)) {
                $remoteRef = "refs/pull/$prNumber/head"
                "+${remoteRef}:refs/remotes/origin/pr/$prNumber"
            }
            try {
                Invoke-Checked git (@('fetch', '--atomic', $repository) + $refspecs)
                $dilihRefspecs = foreach ($dilihCommit in $dilihCommits) {
                    "+${dilihCommit}:refs/larp-updater/dilih/$dilihCommit"
                }
                Invoke-Checked git (@('fetch', '--atomic', '--no-tags', $dilihRepository) + $dilihRefspecs)
                $fork205Ref = 'refs/larp-updater/dilih/pr/205'
                Invoke-Checked git @('fetch', '--no-tags', $dilihRepository, "+refs/pull/205/head:${fork205Ref}")
                $fork205Head = Invoke-Checked git @('rev-parse', $fork205Ref)
                Write-Host "DropItLikeItsHot PR #205 head: $fork205Head"
                foreach ($number in @(197, 108)) {
                    $localRef = "refs/larp-updater/dilih/pr/$number"
                    Invoke-Checked git @('fetch', '--no-tags', $dilihRepository, "+refs/pull/$number/head:${localRef}")
                    $liveHead = Invoke-Checked git @('rev-parse', $localRef)
                    Write-Host "DropItLikeItsHot PR #$number head: $liveHead"
                    $extraForkPrs[$number] = $liveHead
                }
                $extraRefspecs = @($extraForkCommits | ForEach-Object { "+${_}:refs/larp-updater/dilih/$_" })
                Invoke-Checked git (@('fetch', '--atomic', '--no-tags', $dilihRepository) + $extraRefspecs)
                $mainCommit = Invoke-Checked git @('rev-parse', $mainRef)
                Invoke-Checked git @('fetch', '--no-tags', 'https://github.com/Lynat1k/larp.git', "$($presentWait):refs/larp-updater/lynat1k/present-wait")
            } catch {
                Write-Warning "An online input fetch failed. Reverting to the complete reviewed pinned input set, not mixing revisions: $_"
                if (($recoveryManifest.prs.number -join ',') -cne (($prNumbers + $performancePrs) -join ',') -or
                    ($recoveryManifest.dilih -join ',') -cne ($dilihCommits -join ',') -or
                    ($recoveryManifest.extra -join ',') -cne ($extraForkCommits -join ',') -or
                    $recoveryManifest.present_wait -cne $presentWait) { throw 'Fallback manifest does not cover this selected stack.' }
                Assert-LarpPatchArchives $recoveryManifest $PSScriptRoot
                Restore-LarpInputRefs $recoveryManifest $PSScriptRoot $SourceRoot
                $mainCommit = $recoveryManifest.main
                $fork205Head = $recoveryManifest.fork205
                $extraForkPrs = @{}
                foreach ($row in $recoveryManifest.fork_prs) { $extraForkPrs[[int]$row.number] = $row.commit }
                $FrozenInputs = $recoveryManifestPath
                $inputSource = 'pinned-recovery'
            }
            $performanceInventory = Get-Content -LiteralPath (Join-Path $PSScriptRoot 'performance-candidates.json') -Raw | ConvertFrom-Json
            foreach ($number in (@(1955) + $newPerformancePrs)) {
                $candidate = @($performanceInventory.candidates | Where-Object url -ceq "https://github.com/larpcity/larp/pull/$number")
                if ($candidate.Count -ne 1) { throw "Missing reviewed performance candidate #$number." }
                if (@($candidate[0].revisions | Where-Object status -ceq 'INTEGRATED').Count) { continue }
                $liveHead = (Invoke-Checked git @('rev-parse', "refs/remotes/origin/pr/$number")).Trim()
                $approved = @($candidate[0].revisions | Where-Object { $_.status -ceq 'APPROVED' -and $_.sha -ceq $liveHead })
                if ($approved.Count -ne 1) { throw "First integration of #$number requires approval of live head $liveHead." }
            }
            $attempt = Save-LarpBuildAttempt -Path $attemptFile -MainCommit $mainCommit -PrNumbers ($prNumbers + $performancePrs) -DilihCommits $dilihCommits -Fork205Head $fork205Head -ExtraForkPrs $extraForkPrs -ExtraForkCommits $extraForkCommits -PresentWait $presentWait -FrozenInputs $FrozenInputs -MigrationRoot $PSScriptRoot -SourceRoot $SourceRoot -InputSource $inputSource
        }
        $audit = $null
        . (Join-Path $PSScriptRoot 'resolver\BuildSummary.ps1')
        $previous = Get-LarpPreviousValidatedManifest $SourceRoot
        Write-Host "[LARP summary context] Previous upstream: $($previous.upstream.commit) | Current upstream: $mainCommit"
        Write-Host "[LARP summary context] Custom updater: $(Invoke-Checked git @('-C',(Split-Path -Parent $PSScriptRoot),'rev-parse','HEAD'))"
        $performanceRecord = Get-Content -LiteralPath (Join-Path $PSScriptRoot 'performance-candidates.json') -Raw | ConvertFrom-Json
        $discovery = $performanceRecord.latest_discovery
        if ($discovery.summary) { Write-Host "[LARP summary context] Performance discovery: $($discovery.summary)" }
        foreach ($candidate in $discovery.recommendations) {
            $reviewed = ($performanceRecord.candidates | Where-Object url -ceq $candidate.url).revisions |
                Where-Object sha -ceq $candidate.sha | Select-Object -First 1
            Write-Host "[LARP summary context] Approval pending: $($candidate.url) at $($candidate.sha). $($reviewed.benefit) Evidence [$($reviewed.evidence.kind)]: $($reviewed.evidence.summary)"
        }
        if ($attempt.audit_required -or $AuditOnly -or $AuditReview) {
            Enter-LarpBuildStage 'Audit selected integrations against pinned upstream'
            $auditDir = Join-Path $SourceRoot 'target\larp-integration-audits'
            New-Item -ItemType Directory -Force -Path $auditDir | Out-Null
            $auditPath = Join-Path $auditDir "$($attempt.id).json"
            if (-not (Test-Path -LiteralPath $auditPath -PathType Leaf)) {
                New-LarpIntegrationAudit -Attempt $attempt -OutputPath $auditPath -MigrationRoot $PSScriptRoot -AllowArchivedMetadata:([bool]($attempt.input_source)) | Out-Null
            }
            $audit = Get-Content -LiteralPath $auditPath -Raw | ConvertFrom-Json
            Assert-LarpAuditInputs $audit $attempt
            if ($AuditOnly) { Write-Host "Pinned integration audit: $auditPath"; return }
            if ($AuditReview -or $audit.status -cne 'REVIEWED') {
                Complete-LarpIntegrationAudit -Audit $audit -ReviewPath $AuditReview -OutputPath $auditPath
            }
            foreach ($item in $audit.integrations) { Write-Host "[LARP summary context] Audit $($item.id): $($item.classification) [$($item.action)] $($item.head)" }
        }
        Invoke-Checked git @('switch', '--detach', $mainCommit)
        Write-Host "Main commit: $mainCommit"

        $gitIdentity = @(
            '-c', 'user.name=LARP Custom Updater',
            '-c', 'user.email=larp-custom@localhost',
            '-c', 'commit.gpgsign=false'
        )
        $mergeOptions = $gitIdentity + @('-c', 'rerere.enabled=false', '-c', 'rerere.autoupdate=false')
        foreach ($prNumber in $prNumbers) {
            Enter-LarpBuildStage "Integrate upstream PR #$prNumber"
            if (-not (Test-LarpRetainIntegration "upstream-pr-$prNumber" $audit $gitIdentity $PSScriptRoot)) { continue }
            $prCommit = Invoke-Checked git @('rev-parse', "refs/remotes/origin/pr/$prNumber")
            Write-Host "Applying PR #$prNumber at $prCommit"
            $message = "Apply LARP PR #$prNumber"
            try {
                Invoke-Checked git ($mergeOptions + @('merge', '--no-edit', '--no-ff', '-m', $message, $prCommit))
            } catch {
                $mergeError = $_
                $mergeHead = Invoke-Checked git @('rev-parse', '--git-path', 'MERGE_HEAD')
                if (-not (Test-Path -LiteralPath $mergeHead)) { throw }
                try {
                    if (-not (Resolve-KnownPrMerge -PrNumber $prNumber)) { throw $mergeError }
                    Assert-LarpMergeResolved
                    Invoke-Checked git ($gitIdentity + @('commit', '-m', $message))
                } catch {
                    $resolutionError = $_
                    Write-Host "Unresolved PR #$prNumber; index stages and conflict diff follow:"
                    Invoke-LarpLoggedCommand git @('ls-files', '-u')
                    Invoke-LarpLoggedCommand git @('diff', '--cc', '--no-ext-diff')
                    Invoke-Checked git @('merge', '--abort')
                    throw "Could not apply PR #$prNumber to the custom stack. No build or install was attempted. $resolutionError"
                }
            }
        }

        function Invoke-LarpRayReconstructionPort {
        Enter-LarpBuildStage 'Apply DLSS Ray Reconstruction port'
        Write-Host 'Checking the DropItLikeItsHot DLSS Ray Reconstruction patch.'
        $rrTempPatch = [IO.Path]::GetTempFileName()
        try {
            # Git for Windows may check out patch archives as CRLF. Git apply
            # expects LF patch records, irrespective of the checkout settings.
            $rrText = [IO.File]::ReadAllText($rrPatchPath).Replace("`r`n", "`n")
            $fgSource = Get-Content -LiteralPath 'crates/larp-gpu/src/dlssfg.rs' -Raw
            if ($fgSource -cmatch '(?s)fn seed_inputs_for_test\(\) -> TestInputsGuard \{(?:(?!\n\}).)*pending\.push\(\(0x1234, inputs\(&copies\)\)\);(?:(?!\n\}).)*\*held\(&SUBMITTED\) = Some\(inputs\(&copies\)\);\s*\*held\(&COPIES\) = Some\(copies\);') {
                # The refreshed #1558 test fixture finishes both borrows before moving copies.
                $oldSeedHunk = [regex]'(?m)^@@[^\n]* fn seed_inputs_for_test\(\) -> TestInputsGuard \{\n(?:[ +\-][^\n]*\n)*?-    \*held\(&COPIES\) = Some\(copies\);\n\+    \*held\(&COPIES\) = Some\(copies\.clone\(\)\);\n(?: [^\n]*\n)*'
                if ($oldSeedHunk.Matches($rrText).Count -ne 1) { throw 'Unexpected RR test fixture hunk.' }
                $rrText = $oldSeedHunk.Replace($rrText, '', 1)
                Write-Host 'DLSS RR: retain #1558 test fixture borrowing before ownership transfer.'
            }
            $dlssSource = Get-Content -LiteralPath 'crates/larp-gpu/src/dlss.rs' -Raw
            $presetContext = '         parse_negate_jitter, plan_reactive_transition, with_reactive_transition,'
            if ($dlssSource.Contains('parse_negate_jitter, parse_preset, plan_reactive_transition, with_reactive_transition,')) {
                if ([regex]::Matches($rrText,[regex]::Escape($presetContext)).Count -ne 1) { throw 'Unexpected RR preset test import context.' }
                $rrText = $rrText.Replace($presetContext,$presetContext.Replace('parse_negate_jitter,','parse_negate_jitter, parse_preset,'))
            }
            $newCameraCall = '    let view = inputs.camera.as_ref().and_then(|camera| View::of(camera, &inputs));'
            if ($fgSource.Contains($newCameraCall)) {
                $cameraHunk = '(?m)^@@[^\n]* fn for_streamline\(\) -> Option<ForStreamline> \{\n(?:[ +\-][^\n]*\n)*?-    let recorded = inputs\.camera\.as_ref\(\)\.and_then\(\|camera\| View::of\(camera, &inputs\)\);\n\+    let recorded = inputs\.camera\.as_ref\(\)\.and_then\(\|camera\| View::of\(camera, inputs\.planes, inputs\.fov, inputs\.depth_inverted\)\);\n(?: [^\n]*\n)*'
                if ([regex]::Matches($rrText,$cameraHunk).Count -ne 1) { throw 'Unexpected RR camera signature hunk.' }
                $cameraReplacement = @(
                    '@@ -2687,4 +2698,4 @@'
                    '     };'
                    "-$newCameraCall"
                    ('+' + $newCameraCall.Replace('View::of(camera, &inputs)','View::of(camera, inputs.planes, inputs.fov, inputs.depth_inverted)'))
                    '     let mut earlier = held(&SL_EARLIER);'
                    '     let camera_changed = earlier.is_some() != view.is_some();'
                    ''
                ) -join [char]10
                $rrText = [regex]::Replace($rrText,$cameraHunk,$cameraReplacement)
                Write-Host 'DLSS RR: preserve upstream projection validation and adapt the title-camera call.'
            }
            [IO.File]::WriteAllText($rrTempPatch, $rrText, [Text.UTF8Encoding]::new($false))
            # The archived RR port includes full preimage blob IDs. Try an exact
            # application first, then a real three-way merge with the current PR stack.
            # Never accept a partial patch or overwrite a conflicting source file.
            $rrDocPaths = @([regex]::Matches($rrText, '(?m)^diff --git a/(.+?) b/(.+?)$') | ForEach-Object {
                $path = $_.Groups[2].Value
                if (Test-LarpDocumentationPath $path) { $path }
            } | Select-Object -Unique)
            $rrDocExcludes = @($rrDocPaths | ForEach-Object { "--exclude=$_" })
            # Source hunks are mandatory; documentation is applied independently.
            if (Test-LarpGitApply -Arguments (@('apply', '--check', '--index') + $rrDocExcludes + @('--', $rrTempPatch))) {
                Invoke-Checked git (@('apply', '--index') + $rrDocExcludes + @('--', $rrTempPatch))
            } else {
                Write-Host 'DLSS RR: exact source context changed; attempting a three-way application.'
                Invoke-Checked git (@('apply', '--3way', '--index') + $rrDocExcludes + @('--', $rrTempPatch))
            }
            foreach ($rrDocPath in $rrDocPaths) {
                if (Test-LarpGitApply -Arguments @('apply', '--check', '--index', "--include=$rrDocPath", '--', $rrTempPatch)) {
                    Invoke-Checked git @('apply', '--index', "--include=$rrDocPath", '--', $rrTempPatch)
                    Write-Host "DLSS RR: applied documentation $rrDocPath."
                } else {
                    Write-Warning "DLSS RR: retained current documentation $rrDocPath; archived hunks no longer match."
                }
            }
            if (@(Invoke-Checked git @('ls-files', '-u')).Count -ne 0) {
                throw 'Unresolved DLSS RR index entries remain.'
            }
            Invoke-Checked git @('diff', '--cached', '--check') | Out-Host
        } catch {
            $rrError = $_
            Write-Host 'Unresolved DLSS RR port; index stages and conflict diff follow:'
            Invoke-LarpLoggedCommand git @('ls-files', '-u')
            Invoke-LarpLoggedCommand git @('diff', '--cc', '--no-ext-diff')
            Invoke-Checked git @('reset', '--hard', 'HEAD') | Out-Host
            throw "The DLSS Ray Reconstruction patch did not apply to the merged PR stack. Build and install were skipped. $rrError"
        } finally {
            Remove-Item -LiteralPath $rrTempPatch -Force -ErrorAction SilentlyContinue
        }
        Invoke-Checked git ($gitIdentity + @(
            'commit', '-m', 'Port DropItLikeItsHot DLSS Ray Reconstruction',
            '-m', 'Source: RicerBoy/DropItLikeItsHot@5e7292bb73a159731933d811bf557787719bd534'
        ))
        }
        if (Test-LarpRetainIntegration 'dlss-rr' $audit $gitIdentity $PSScriptRoot) { Invoke-LarpRayReconstructionPort }

        $pickOptions = $mergeOptions + @('-c', 'core.editor=true')
        foreach ($dilihCommit in $dilihCommits) {
            Enter-LarpBuildStage "Integrate fork commit $($dilihCommit.Substring(0, 7))"
            if (-not (Test-LarpRetainIntegration "fork-$dilihCommit" $audit $gitIdentity $PSScriptRoot)) { continue }
            if ($dilihCommit -in @('dae497b13d5ff054c4841e0941eb4e80e16d3aec', 'f0fcc23866c091b89c2273b7b5a88497009fa0bf')) {
                Write-Host "Porting DropItLikeItsHot $dilihCommit onto the current custom stack"
                try {
                    if ($dilihCommit.StartsWith('dae497b1')) {
                        Apply-LarpTexturePort -Commit $dilihCommit
                        $message = 'Port DILIH filled texture levels and culling waits'
                    } else {
                        Apply-LarpPrecompilePort
                        $message = 'Port DILIH offline pipeline precompile to current catalog and cache APIs'
                    }
                    Invoke-Checked git @('diff', '--cached', '--check') | Out-Host
                    Invoke-Checked git ($gitIdentity + @('commit', '-m', $message, '-m', "Adapted from RicerBoy/DropItLikeItsHot@$dilihCommit (GPL-3.0-or-later).")) | Out-Host
                } catch {
                    $portError = $_
                    Invoke-Checked git @('reset', '--hard', 'HEAD') | Out-Host
                    throw "Could not port $dilihCommit. No build or install was attempted. $portError"
                }
                continue
            }
            Write-Host "Cherry-picking DropItLikeItsHot $dilihCommit"
            try {
                Invoke-Checked git ($pickOptions + @('cherry-pick', '-x', $dilihCommit))
            } catch {
                $pickError = $_
                $pickHead = Invoke-Checked git @('rev-parse', '--git-path', 'CHERRY_PICK_HEAD')
                if (-not (Test-Path -LiteralPath $pickHead)) { throw }
                try {
                    $unmerged = @(Invoke-Checked git @('diff', '--name-only', '--diff-filter=U'))
                    $forkDocs = @('CHANGELOG.md', 'CREDITS.md', 'README.md')
                    if ($dilihCommit -eq $dilihHdrCommit -and
                        ($unmerged -join "`n") -ceq ($forkDocs -join "`n")) {
                        Write-Host 'Resolving the HDR cherry-pick. Keep the LARP README and the incoming HDR code.'
                        Invoke-Checked git @('rm', '--', 'CHANGELOG.md', 'CREDITS.md')
                        Invoke-Checked git @('restore', '--source=HEAD', '--staged', '--worktree', '--', 'README.md')
                    } else {
                        Resolve-LarpDocumentationConflicts
                    }
                    if (@(Invoke-Checked git @('ls-files', '-u')).Count -gt 0) {
                        throw 'Unmerged index entries remain.'
                    }
                    Invoke-Checked git ($pickOptions + @('cherry-pick', '--continue'))
                } catch {
                    $resolutionError = $_
                    Write-Host "Unresolved cherry-pick $dilihCommit; index stages and conflict diff follow:"
                    Invoke-LarpLoggedCommand git @('ls-files', '-u')
                    Invoke-LarpLoggedCommand git @('diff', '--cc', '--no-ext-diff')
                    Invoke-Checked git ($pickOptions + @('cherry-pick', '--abort'))
                    throw "Could not apply DropItLikeItsHot $dilihCommit. No build or install was attempted. $resolutionError"
                }
            }
        }

        # Apply the selected fork PR's actual change, not its unrelated branch ancestry.
        # Current PR 205 is a single-commit change. Future revisions with another
        # history need review rather than accidentally importing a fork release.
        function Invoke-LarpFork205Port {
        Enter-LarpBuildStage 'Apply fork PR #205'
        $reviewed205 = '36a3a3d6cdbd75a8f420b7a9dd77eba830eba32a'
        if ($fork205Head -ne $reviewed205) {
            throw "DropItLikeItsHot PR #205 has changed to $fork205Head; refresh its targeted port before building."
        }
        $patch205 = Join-Path $PSScriptRoot 'RicerBoy-DropItLikeItsHot-PR205.patch'
        $tmp205 = [IO.Path]::GetTempFileName()
        try {
            # Apply the three functional hunks; append the regression test at
            # file scope because upstream has additional overlay tests.
            $text205 = [IO.File]::ReadAllText($patch205).Replace("`r`n", "`n")
            $testPattern205 = '(?ms)^@@ [^\n]*\n(?:(?!^@@ |^diff --git )[^\n]*\n)*'
            $tests205 = @([regex]::Matches($text205, $testPattern205) | Where-Object { $_.Value.Contains('+mod hdr_encode_tests {') })
            if ($tests205.Count -ne 1) { throw 'Unexpected PR 205 test hunk' }
            $test205 = (($tests205[0].Value -split "`n") | Where-Object { $_.StartsWith('+') } | ForEach-Object { $_.Substring(1) }) -join "`n"
            $test205 = $test205.Replace('Picture { width, height, pixels }', 'Picture { width, height, pixels, rgba: None }')
            $code205 = $text205.Remove($tests205[0].Index, $tests205[0].Length)
            [IO.File]::WriteAllText($tmp205, $code205, [Text.UTF8Encoding]::new($false))
            # The frozen HUD/HDR predecessor accepts full context. Keep the
            # previously reviewed reduced-context fallback for older attempts.
            $frozen205 = $FrozenInputs -and $mainCommit.Trim() -ceq '7e484178ec24da37b356003503a1a73b6405e6aa'
            if ($frozen205) {
                Invoke-Checked git @('apply','--cached','--check',$tmp205) | Out-Host
                Invoke-Checked git @('apply','--cached',$tmp205) | Out-Host
            } else {
                Invoke-Checked git @('apply', '--cached', '--check', '-C1', '--whitespace=nowarn', $tmp205) | Out-Host
                Invoke-Checked git @('apply', '--cached', '-C1', '--whitespace=nowarn', $tmp205) | Out-Host
            }
            Invoke-Checked git @('restore', '--worktree', '--', 'crates/larp-gpu/src/overlay.rs') | Out-Host
            Add-LarpSource 'crates/larp-gpu/src/overlay.rs' $test205
            if ($frozen205) {
                $extra205 = [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'hdr-overlay-tests.rs'))
                Add-LarpSource 'crates/larp-gpu/src/overlay.rs' $extra205
            }
            Invoke-Checked git @('diff', '--cached', '--check') | Out-Host
            Invoke-Checked git ($gitIdentity + @('commit', '-m', 'Port DropItLikeItsHot PR #205 HDR overlay encoding cache', '-m', "Source: RicerBoy/DropItLikeItsHot@$fork205Head")) | Out-Host
        } catch {
            $error205 = $_
            Invoke-Checked git @('reset', '--hard', 'HEAD') | Out-Host
            throw "Could not port DropItLikeItsHot PR #205. No build or install attempted. $error205"
        } finally {
            Remove-Item -LiteralPath $tmp205 -Force -ErrorAction SilentlyContinue
        }

        }
        if (Test-LarpRetainIntegration 'fork-pr-205' $audit $gitIdentity $PSScriptRoot) { Invoke-LarpFork205Port }
        Enter-LarpBuildStage 'Apply additional fork ports'
        . (Join-Path $PSScriptRoot 'Apply-SelectedForkPorts.ps1')
        Invoke-SelectedForkPorts -GitIdentity $gitIdentity -MigrationRoot $PSScriptRoot -Audit $audit `
            -ForkHeads $extraForkPrs -ReviewedHeads $reviewedExtraForkPrs

        function Merge-LarpPerformancePr([int]$prNumber) {
            Enter-LarpBuildStage "Integrate performance PR #$prNumber"
            if (-not (Test-LarpRetainIntegration "upstream-pr-$prNumber" $audit $gitIdentity $PSScriptRoot)) { return }
            $prCommit = Invoke-Checked git @('rev-parse', "refs/remotes/origin/pr/$prNumber")
            Write-Host "Applying PR #$prNumber at $prCommit"
            $message = "Apply LARP PR #$prNumber"
            try {
                Invoke-Checked git ($mergeOptions + @('merge', '--no-edit', '--no-ff', '-m', $message, $prCommit))
            } catch {
                $mergeError = $_
                $mergeHead = Invoke-Checked git @('rev-parse', '--git-path', 'MERGE_HEAD')
                if (-not (Test-Path -LiteralPath $mergeHead)) { throw }
                try {
                    if (-not (Resolve-KnownPrMerge -PrNumber $prNumber)) { throw $mergeError }
                    Assert-LarpMergeResolved
                    Invoke-Checked git ($gitIdentity + @('commit', '-m', $message))
                } catch {
                    $resolutionError = $_
                    Write-Host "Unresolved PR #$prNumber; index stages and conflict diff follow:"
                    Invoke-LarpLoggedCommand git @('ls-files', '-u')
                    Invoke-LarpLoggedCommand git @('diff', '--cc', '--no-ext-diff')
                    Invoke-Checked git @('merge', '--abort')
                    throw "Could not apply PR #$prNumber to the custom stack. No build or install was attempted. $resolutionError"
                }
            }
        }
        foreach ($prNumber in $performancePrs) {
            if ($prNumber -ne 2016 -and $prNumber -notin $latestPerformancePrs) { Merge-LarpPerformancePr $prNumber }
        }

        Enter-LarpBuildStage 'Verify source integration'
        # PR #1959 can return from ExecuteCommandLists before its CPU worker
        # has published the fence. The D3D12 test must observe worker completion
        # without opening the GPU gate or waiting for the GPU to finish.
        $waitTestPath = 'crates/larp-gpu/src/list/wait_tests.rs'
        $oldWaitTest = @'
fn submit(queue: &GuestObject, list: &GuestObject) {
    assert_eq!(close(list.0), S_OK);
    let execute: extern "system" fn(This, u32, *const This) = unsafe { transmute(queue.slot(10)) };
    execute(queue.0, 1, &list.0);
}
'@
        $newWaitTest = @'
fn submit(queue: &GuestObject, list: &GuestObject) {
    assert_eq!(close(list.0), S_OK);
    let execute: extern "system" fn(This, u32, *const This) = unsafe { transmute(queue.slot(10)) };
    execute(queue.0, 1, &list.0);
    // Observe submission on the CPU without waiting for the gated GPU work.
    crate::queue::flush_async_if_external();
}
'@
        $waitTest = (Get-Content -LiteralPath $waitTestPath -Raw).Replace("`r`n", "`n")
        $hasAsyncSubmit = Select-String -LiteralPath 'crates/larp-gpu/src/queue.rs' -SimpleMatch 'fn flush_async_if_external(' -Quiet
        if ($hasAsyncSubmit -and -not $waitTest.Contains($newWaitTest.Replace("`r`n", "`n"))) {
            try {
                Edit-LarpSource $waitTestPath $oldWaitTest $newWaitTest
                Assert-LarpMergeResolved
                Invoke-Checked git ($gitIdentity + @('commit', '-m', 'Adapt D3D12 cross-queue test to asynchronous submission'))
            } catch {
                Invoke-Checked git @('restore', '--source=HEAD', '--staged', '--worktree', '--', $waitTestPath) | Out-Host
                throw
            }
        }

        Invoke-LarpMaintenanceSourceUpdates -GitIdentity $gitIdentity -MigrationRoot $PSScriptRoot -Audit $audit
        Invoke-LarpDilihReleasePorts -Pinned $attempt.extra -Audit $audit -GitIdentity $gitIdentity -MigrationRoot $PSScriptRoot -Release '1.2.3' -Groups $larpDilih123Groups
        Invoke-LarpDilihReleasePorts -Pinned $attempt.extra -Audit $audit -GitIdentity $gitIdentity -MigrationRoot $PSScriptRoot -Release '1.2.4' -Groups $larpDilih124Groups
        Invoke-LarpPinnedPipelineCompatibility -GitIdentity $gitIdentity -MigrationRoot $PSScriptRoot
        if ($attempt.present_wait) {
            Enter-LarpBuildStage 'Integrate approved #433 present wait'
            if (Test-LarpRetainIntegration 'present-wait-433' $audit $gitIdentity $PSScriptRoot) {
                $patch = Join-Path $PSScriptRoot "Lynat1k-larp-commit-$($attempt.present_wait).patch"
                $tmp = [IO.Path]::GetTempFileName()
                try {
                    [IO.File]::WriteAllText($tmp, [IO.File]::ReadAllText($patch).Replace("`r`n", "`n"), [Text.UTF8Encoding]::new($false))
                    Invoke-Checked git @('apply','--check','--index','--',$tmp) | Out-Host
                    Invoke-Checked git @('apply','--index','--',$tmp) | Out-Host
                    Assert-LarpMergeResolved
                    Invoke-Checked git ($gitIdentity + @('commit','-m','Port opt-in #433 present wait','-m',"Source: Lynat1k/larp@$($attempt.present_wait).")) | Out-Host
                } finally { Remove-Item -LiteralPath $tmp -Force }
            }
        }
        # Lease adaptation uses the final shader pack, binding plans and
        # shader-dump filter from the earlier compatibility and release ports.
        if ($performancePrs -contains 2016) {
            Merge-LarpPerformancePr 2016
            if ((Test-Path -LiteralPath 'crates/larp-gpu/src/pipeline/translations.rs') -and (Update-LarpTranslationCacheTestPlan)) {
                Assert-LarpMergeResolved
                Invoke-Checked git ($gitIdentity + @('commit', '-m', 'Initialize the cached binding plan in the #2016 test fixture'))
            }
        }
        foreach ($prNumber in $latestPerformancePrs) {
            if ($prNumber -notin $performancePrs) { continue }
            if ($prNumber -eq 2843 -and $performancePrs -contains 2811) {
                $nvidiaHead = (Invoke-Checked git @('rev-parse','refs/remotes/origin/pr/2811')).Trim()
                Invoke-Checked git @('merge-base','--is-ancestor',$nvidiaHead,'HEAD') | Out-Null
                Assert-LarpNvidiaManifestIdentity ([IO.File]::ReadAllText((Join-Path $SourceRoot 'crates/larp-gpu/src/pipeline/manifest.rs')))
            }
            if ($prNumber -eq 1643) {
                $sameFrameHead = (Invoke-Checked git @('rev-parse','refs/remotes/origin/pr/1642')).Trim()
                Invoke-Checked git @('merge-base','--is-ancestor',$sameFrameHead,'HEAD') | Out-Null
                $meshHead = (Invoke-Checked git @('rev-parse','refs/remotes/origin/pr/1643')).Trim()
                Invoke-Checked git @('merge-base','--is-ancestor',$sameFrameHead,$meshHead) | Out-Null
            }
            if ($prNumber -eq 2998) {
                Enter-LarpBuildStage 'Integrate approved #2998 atmospheric fog tile bounds'
                if (Test-LarpRetainIntegration 'upstream-pr-2998' $audit $gitIdentity $PSScriptRoot) {
                    Invoke-LarpFogBoundsPort -MigrationRoot $PSScriptRoot -GitIdentity $gitIdentity
                }
                continue
            }
            if ($prNumber -eq 3096) {
                Enter-LarpBuildStage 'Integrate approved #3096 local shadow atlas layout'
                if (Test-LarpRetainIntegration 'upstream-pr-3096' $audit $gitIdentity $PSScriptRoot) {
                    Invoke-LarpShadowAtlasPort -MigrationRoot $PSScriptRoot -GitIdentity $gitIdentity
                }
                continue
            }
            Merge-LarpPerformancePr $prNumber
            if ($prNumber -eq 3157) { Invoke-LarpFrozenNrOverlayPort -MigrationRoot $PSScriptRoot -GitIdentity $gitIdentity }
            if ($prNumber -eq 2843 -and $performancePrs -contains 2811) {
                Assert-LarpNvidiaManifestIdentity ([IO.File]::ReadAllText((Join-Path $SourceRoot 'crates/larp-gpu/src/pipeline/manifest.rs')))
            }
        }
        if ($performancePrs -contains 2811 -and $performancePrs -contains 2843) {
            Assert-LarpNvidiaManifestIdentity ([IO.File]::ReadAllText((Join-Path $SourceRoot 'crates/larp-gpu/src/pipeline/manifest.rs')))
        }
        # The wheelchair port belongs to the new approved stack; historical attempts remain unchanged.
        if ($performancePrs -contains 1432 -and $performancePrs -contains 3157) {
            Enter-LarpBuildStage 'Integrate approved GreedTV92 wheelchair input fix'
            $wheelchairPatch = Join-Path $PSScriptRoot 'ports\GreedTV92-fd74c9f-wheelchair.patch'
            if (Test-LarpGitApply -Arguments @('apply','--reverse','--check','--index','--',$wheelchairPatch)) {
                Write-Host 'Wheelchair input patch already present in source.'
            } else {
                Invoke-Checked git @('apply','--check','--index','--',$wheelchairPatch) | Out-Host
                Invoke-Checked git @('apply','--index','--',$wheelchairPatch) | Out-Host
                Assert-LarpMergeResolved
                Invoke-Checked git ($gitIdentity + @('commit','-m','Port wheelchair passenger input classification','-m','Source: GreedTV92/CNF-Mouse-Keyboard fd74c9f0f18d5c990b2b8f86d4a663f87ba72e07 (GPL-3.0-or-later).')) | Out-Host
            }
        }
        if ($attempt.extra -contains $weatherCommit) {
            Enter-LarpBuildStage 'Integrate approved DILIH #209 weather fix'
            if (Test-LarpRetainIntegration "fork-$weatherCommit" $audit $gitIdentity $PSScriptRoot) {
                $weatherPatch = Join-Path $PSScriptRoot 'ports\DILIH-PR209-weather.patch'
                $weatherTmp = [IO.Path]::GetTempFileName()
                try {
                    [IO.File]::WriteAllText($weatherTmp,[IO.File]::ReadAllText($weatherPatch).Replace("`r`n","`n"),[Text.UTF8Encoding]::new($false))
                    if (Test-LarpGitApply -Arguments @('apply','--reverse','--check','--index','--',$weatherTmp)) {
                        Write-Host 'DILIH #209 weather port already present.'
                    } else {
                        Invoke-Checked git @('apply','--check','--index','--',$weatherTmp) | Out-Host
                        Invoke-Checked git @('apply','--index','--',$weatherTmp) | Out-Host
                        Assert-LarpMergeResolved
                        Invoke-Checked git ($gitIdentity + @('commit','-m','Port DILIH #209 dynamic weather and seasons','-m',"Source: RicerBoy/DropItLikeItsHot@$weatherCommit; original sov87 PR #209.")) | Out-Host
                    }
                } finally { Remove-Item -LiteralPath $weatherTmp -Force -ErrorAction SilentlyContinue }
            }
        }
        $commit = Invoke-Checked git @('rev-parse', 'HEAD')
        $shortCommit = $commit.Substring(0, 7)
        Write-Host "[LARP summary context] Source: $commit | Tree: $(Invoke-Checked git @('rev-parse','HEAD^{tree}'))"
        Enter-LarpBuildStage 'Record runtime configuration audit evidence'
        $sample = Join-Path $PSScriptRoot 'samples\launch.ps1'
        $sampleTokens = $sampleErrors = $null
        $null = [System.Management.Automation.Language.Parser]::ParseFile($sample,[ref]$sampleTokens,[ref]$sampleErrors)
        if ($sampleErrors) { throw "Sample launcher syntax failed: $($sampleErrors -join ' | ')" }
        $summaryEvidence = Get-LarpRuntimeConfigEvidence $SourceRoot $commit (Split-Path -Parent $PSScriptRoot) $previous
        $summaryEvidence.recommendations = @(Get-LarpRuntimeRecommendations $PSScriptRoot)
        foreach ($line in ($summaryEvidence.configuration + $summaryEvidence.samples + $summaryEvidence.recommendations)) {
            Write-Host "[LARP summary context] $line"
        }
        if ($PatchOnly) {
            Write-Host "Verified and applied the custom PRs, DLSS RR patch, and DropItLikeItsHot fixes at $commit"
            Write-Host "Source checkout: $SourceRoot"
            return
        }
        Write-Host "Building custom revision: $commit"

        $targetDir = Join-Path $SourceRoot 'target'
        $builtShaders = Join-Path $targetDir 'shader-replace'
        # This is generated build output. Start fresh so removed upstream shaders cannot carry over.
        if (Test-Path -LiteralPath $builtShaders) {
            $shaderDir = Get-Item -LiteralPath $builtShaders -Force
            if ($shaderDir.Attributes -band [System.IO.FileAttributes]::ReparsePoint) {
                throw "Generated shader output is a link. Use a fresh -SourceRoot."
            }
            Remove-Item -LiteralPath $builtShaders -Recurse -Force
        }

        $validation = Invoke-LarpBuildTests -SourceRoot $SourceRoot -Target $target -TargetDir $targetDir
        Confirm-LarpAuditedRegressions $audit $validation
        # Upstream release emits line tables. Override it for the deployed executable.
        $releaseCargoArguments = @(
            'rustc', '--locked', '--release', '--no-default-features',
            '--config', 'profile.release.opt-level=3',
            '--config', 'profile.release.debug=0',
            '--config', 'profile.release.debug-assertions=false',
            '--config', 'profile.release.strip=true',
            '-p', 'larp', '--bin', 'larp', '--target', $target, '--target-dir', $targetDir,
            '--', '-C', 'link-arg=/DEBUG:NONE'
        )
        Enter-LarpBuildStage 'Compile Windows release'
        $releaseLog = Join-Path $targetDir "larp-validation\release-$($attempt.id)-$shortCommit.log"
        $validation.release = Invoke-LarpValidationCommand cargo $releaseCargoArguments $releaseLog
        if ($validation.release.exit_code -ne 0) { throw "Release compilation failed. See $releaseLog." }

        Enter-LarpBuildStage 'Validate executable and shaders'
        $builtExe = Join-Path $targetDir "$target\release\larp.exe"
        if (-not (Test-Path -LiteralPath $builtExe -PathType Leaf) -or
            -not (Test-Path -LiteralPath $builtShaders -PathType Container)) {
            throw 'The build did not produce the expected executable and shader directory.'
        }
        $shaderCount = @(Get-ChildItem -LiteralPath $builtShaders -Recurse -File -Filter '*.dxil').Count
        if ($shaderCount -eq 0) {
            throw 'The build did not produce any replacement shaders.'
        }
        # Preserve Cargo's output. Some link configurations leave a CodeView PDB reference.
        $releaseCopyDir = Join-Path $targetDir 'larp-deploy'
        New-Item -ItemType Directory -Path $releaseCopyDir -Force | Out-Null
        $releaseCopy = Join-Path $releaseCopyDir 'larp.exe'
        Copy-Item -LiteralPath $builtExe -Destination $releaseCopy -Force
        Assert-StrippedWindowsExe -Path $releaseCopy -RemoveCodeView
        Assert-StrippedWindowsExe -Path $releaseCopy
        $builtExe = $releaseCopy
        Write-Host 'Verified Windows x64 executable without debug symbols.'
        $hash = (Get-FileHash -LiteralPath $builtExe -Algorithm SHA256).Hash
        Enter-LarpBuildStage 'Publish reproducible build snapshots'
        Write-Host 'Collecting and publishing successful build snapshot (GitHub authentication may be required)...'
        . (Join-Path $PSScriptRoot 'Save-BuildSnapshot.ps1')
        $snapshot = Save-LarpBuildSnapshot -MigrationRoot $PSScriptRoot -SourceRoot $SourceRoot -SourceCommit $commit `
            -UpstreamCommit $mainCommit -OriginalPrs $prNumbers -PerformancePrs $performancePrs `
            -DilihCommits $dilihCommits -Fork205Head $fork205Head -ExtraForkPrs $extraForkPrs `
            -ExtraForkCommits $extraForkCommits -Target $target -CargoArguments $releaseCargoArguments `
            -BuiltExe $builtExe -BuiltShaders $builtShaders -AttemptId $attempt.id -Validation $validation -IntegrationAudit $audit `
            -Previous $previous -SummaryEvidence $summaryEvidence
    } finally {
        Pop-Location
    }

    if ($BuildOnly) {
        Write-Host "Built executable: $builtExe"
        Write-Host "Generated shaders: $builtShaders"
        Write-Host "SHA-256 $hash"
        return
    }

    $lock = Open-LarpDeploymentLock $GameRoot
    Invoke-LarpRuntimeSwap -GameRoot $GameRoot -Exe $builtExe -Shaders $builtShaders -Expected $snapshot.outputs `
        -SnapshotId $snapshot.snapshot_id -AttemptId $attempt.id
    if (-not $SkipPrecompile) {
        Enter-LarpBuildStage 'Run installed offline precompile'
        try { Invoke-InstalledPrecompile -Exe $installedExe -Root $GameRoot -Jobs $PrecompileJobs }
        catch { Write-Warning "Build installed successfully, but offline precompile failed: $_" }
    } else { Write-Host 'Offline precompile skipped by request.' }
} finally {
    if ($lock) { $lock.Dispose() }
}
