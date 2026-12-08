function Resolve-LarpNativeFp16Merge {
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
    $frozenHalf = $extended.Replace('c1583fe523bd12e9fdf2f360df423e3cd89bc3b3','e4510645707fc104f00fa4166d5473e12a1f167d').
        Replace('4dc6862041c6929f7d548f7d9f6541540190603f','280276675eb57311c1bc514024fe34575e2abcd8').
        Replace('82ccebe4316fc71b0b54198e9411d94ebb24a4a9','c1dcd7a6140321882db70c3bf52f17ec9b8d2544').
        Replace('b1473651ef21018048172404c57028c76a67385f','d41a8f86769ed62dfc01eaf043166d8328e394bf').
        Replace('6c070bf4e447b5a25c6d7809eb1c59fe50ce9a47','573f02133c73ed719ee871f96b169378f1a84314')
    # The frozen baseline for the enhanced RR port omits only the legacy module declarations.
    $withoutLegacyRr = $frozenHalf.Replace('4d7d0953c60407e6d636885d0c9d76b5cc754747','7581de3a6723bb2f71d109bb838d661cfb2004b8')
    $isFrozenHalf = ($actual -join "`n") -cin @($frozenHalf, $withoutLegacyRr)
    $isCurrent = $isFrozenHalf -or ($actual -join "`n") -cin @($current,$extended)
    # The reviewed rebase keeps the same four semantic overlaps, with the
    # earlier #1534 benchmark module and upstream reciprocal lowering present.
    $freshExports = $exports -join "`n"
    $freshExports = $freshExports.Replace('35bd6d0e2330145db257fc349f84cfef97ae5ec4','3ddd490a269f07210db71e6b820b7c36708e0b7a').
        Replace('feba23b0713070b91c88346234ee2d42e6b9fb6b','0e99a68885960ad4be2955ee1b322df07201d2a9').
        Replace('31b3d02640462b8546a71c48a5749e726d8b93cb','1d6154eeac3ea204ae666d3a59730ee93aab748b')
    $fresh = $freshExports + "`n" + $updated.Replace('a593cfa293a4d1987808a863c844a11d5880cf5e','4e7840058a3fe45ccb41586b682a3b81ec294a8d').
        Replace('f722a7e26e9cb45e696464d098abec57ebcbca11','5af87dbb5b8afb2935ec961daa6c2efa7aef9fd7').
        Replace('cfe24a7bc9c0552fa918a4191449876e93e67cf7','473d51c137fe52e9fdd2668b9d6ad73b9fdd5586')
    $isUpdated = $isCurrent -or ($actual -join "`n") -cin @((($exports + $updated) -join "`n"), $fresh)
    if (-not $isUpdated -and ($actual -join "`n") -cne $legacy) { return $false }
    $paths = @($actual | ForEach-Object { ($_ -split "`t", 2)[1] } | Select-Object -Unique)
    foreach ($path in $paths) {
        $full = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($path)
        $source = [IO.File]::ReadAllText($full)
        $blocks = @(Get-LarpConflictBlocks $source)
        if ($isFrozenHalf -and $path -ceq 'crates/larp-gpu/src/host.rs') {
            # Git factors shared braces and attributes out of the independent EOF tests.
            # Recover the entire original module suffixes and retain the merged prefix.
            $anchor = '(?m)^#\[cfg\(test\)\]\r?\n(?=<<<<<<< )'
            $testAnchors = [regex]::Matches($source,$anchor)
            if ($blocks.Count -ne 2 -or $testAnchors.Count -ne 1) { throw 'Unexpected frozen host test conflict.' }
            $scratch = [IO.Path]::GetTempFileName()
            try {
                $tails = @(foreach ($stage in 2,3) {
                    $blob = (Invoke-Checked git @('rev-parse',":${stage}:$path")).Trim()
                    Write-LarpGitBlob $blob $scratch
                    [IO.File]::ReadAllText($scratch).Replace("`r`n","`n").TrimEnd()
                })
            } finally { Remove-Item -LiteralPath $scratch -Force }
            $oursText, $theirsText = $tails
            $oursTail = [regex]::Match($oursText,'(?ms)^#\[cfg\(test\)\]\nmod nvidia_driver_version_tests \{.*\z')
            $theirsTail = [regex]::Match($theirsText,'(?ms)^#\[cfg\(test\)\]\nmod native16_tests \{.*\z')
            if (-not $oursTail.Success -or -not $theirsTail.Success -or $oursTail.Value -cnotmatch '(?m)^mod fault_address_tests \{') {
                throw 'Missing frozen host regression modules.'
            }
            $fixed = $source.Substring(0,$testAnchors[0].Index) + $oursTail.Value.TrimEnd() + "`n`n" + $theirsTail.Value.TrimEnd() + "`n"
            [IO.File]::WriteAllText($full,$fixed,[Text.UTF8Encoding]::new($false))
            Invoke-Checked git @('add','--',$path) | Out-Host
            continue
        }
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
            $replacement = if ($isFrozenHalf) {
                # The frozen base has neither optional host-float lowering nor the
                # NVIDIA setter from the PR's base. #2811 adds its own setter later.
                $exports = Set-LarpUniqueText $incoming 'host_float_bits, ' ''
                Set-LarpUniqueText $exports 'set_host_nvidia,' 'pin_droppable, set_host_min_wave,'
            } elseif ($isCurrent) {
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
            if ($isFrozenHalf) {
                $incoming = Set-LarpUniqueText $incoming "        hash.update(&larp_shader::emit::host_float_bits().to_le_bytes());$([char]10)" ''
            }
            $replacement = $ours + $incoming
        }
        if (-not ($replacement.Contains('host_native16') -and ($replacement.Contains('pin_droppable') -or ($path.EndsWith('/lib.rs') -and $replacement.Contains('on_background_thread'))))) { throw "Missing FP16 or wave capability in $path." }
        $resolved = $source.Remove($block.Index, $block.Length).Insert($block.Index, $replacement)
        [IO.File]::WriteAllText($full, $resolved, [Text.UTF8Encoding]::new($false))
        Invoke-Checked git @('add', '--', $path) | Out-Host
    }
    if ($isUpdated) { Set-LarpNative16Default }
    if (($actual -join "`n") -ceq $fresh) {
        $docPath = 'docs/environment-variables.md'
        $doc = [IO.File]::ReadAllText($ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($docPath))
        if ($doc -cnotmatch '(?m)^\| `LARP_HOST_NATIVE16` \|') {
            $row = '| `LARP_HOST_NATIVE16` | `0`, `1` | Hardware probe | Native FP16 on a supported device. Use `0` to disable. `1` cannot override a negative device probe. Translation without a device probe requires explicit opt-in. |'
            $anchor = [regex]::Matches($doc, '(?m)^(\| `LARP_NVIDIA_SHADOW_REPLACE` \|[^\r\n]*)\r?\n')
            if ($anchor.Count -ne 1) { throw 'Could not locate the NVIDIA translation settings table.' }
            $doc = $doc.Remove($anchor[0].Index,$anchor[0].Length).
                Insert($anchor[0].Index,$anchor[0].Groups[1].Value + "`n" + $row + "`n")
            [IO.File]::WriteAllText($ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($docPath),$doc,[Text.UTF8Encoding]::new($false))
            Invoke-Checked git @('add','--',$docPath) | Out-Host
        }
    }
    Assert-LarpMergeResolved
    Write-Host 'Resolved #759: include native FP16 and fixed-wave capabilities in shader lowering and cache identity.'
    return $true
}
