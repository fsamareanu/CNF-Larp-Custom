#Requires -Version 5.1

function Get-LarpTranslationConflictDigest {
    param([string]$Text)
    $normalized = (($Text -split "`n" | ForEach-Object { $_.Trim() }) -join "`n").Trim()
    $sha256 = [Security.Cryptography.SHA256]::Create()
    try {
        return [BitConverter]::ToString($sha256.ComputeHash([Text.Encoding]::UTF8.GetBytes($normalized))).Replace('-', '').ToLowerInvariant()
    } finally {
        $sha256.Dispose()
    }
}

function Merge-LarpTranslationCacheConflict {
    param([string]$Path, [string]$Text)

    $source = $Text.Replace("`r`n", "`n")
    $blocks = @(Get-LarpConflictBlocks $source)
    if (-not $blocks.Count) { return }

    foreach ($block in $blocks) {
        $ours = $block.Groups[1].Value
        $incoming = $block.Groups[2].Value
        $replacement = switch -CaseSensitive ($Path) {
            'crates/larp-gpu/src/pipeline.rs' {
                if ($ours.Trim() -ceq 'full_hash: *full.as_bytes(),' -and $incoming.Trim() -ceq 'key: *full.as_bytes(),') { $ours }
                # These two bodies move into make_base/make_quad. Refuse code
                # changes in the old bodies until their port is reviewed.
                elseif ($ours.Contains('fn translated(&self) -> Option<&Translated>') -and
                    (Get-LarpTranslationConflictDigest $ours) -ceq '8267050cdf2a468b56eaddab245f7df83181cadf5fd00be95b9ccac02cb1f10f' -and
                    $incoming.Contains('fn translated(&self) -> Option<TranslationLease>') -and $incoming.Contains('self.lease(Variant::Base)')) { $incoming }
                elseif ($ours.Contains('translate_shader(self, true)') -and
                    (Get-LarpTranslationConflictDigest $ours) -ceq '4ac39a6afb0cebac2a8e54797b2ccf4ff0c301621d14ecb17b5b6e16db78b80e' -and
                    $incoming.Contains('match self.make(variant)') -and $incoming.Contains('Some((Arc::new(translated), bytes))')) { $incoming }
                elseif ($ours.Trim() -ceq "plan: OnceLock::new(),`n    }));" -and $incoming.Trim() -ceq '});') {
                    $ours.Replace('}));', '});')
                }
            }
            'crates/larp-gpu/src/pipeline/host.rs' {
                if ($ours.Trim() -ceq "quad,`n                plan: translated.plan()," -and
                    $incoming.Trim() -ceq 'plan: Plan::of(&*translated),') {
                    $ours -replace '(?m)^ +quad,\n', ''
                }
            }
            'crates/larp-gpu/src/pipeline/make.rs' {
                if ($ours.Trim() -ceq 'full_hash: [0; 32],' -and $incoming.Trim() -ceq 'key: [0; 32],') { $ours }
            }
            'crates/larp-gpu/src/staging.rs' {
                if ($ours.Length -eq 0 -and $incoming.Contains('pub(crate) fn trim(') -and
                    $incoming.Contains('pub(crate) fn reclaim(') -and $incoming.Contains('a.usage.reusable(finished)') -and
                    $source.Contains('impl<B> Staging<B> {') -and $source.Contains('pub(crate) fn trim(&mut self, finished: u64, now: u64) -> Vec<B>')) {
                    $start = $incoming.IndexOf('    /// Takes every spare arena')
                    if ($start -ge 0) { "`n" + $incoming.Substring($start) }
                }
            }
        }
        if ($null -eq $replacement) { return }
        $source = $source.Replace($block.Value, $replacement)
    }

    if ($Path -ceq 'crates/larp-gpu/src/pipeline.rs') {
        $anchors = [ordered]@{
            "    /// Its full content hash: its key in the translation cache.`n    key: [u8; 32],`n" = ''
            'shader: self.key,' = 'shader: self.full_hash,'
            'let mut done = translate(&self.container, false);' = 'let mut done = translate_shader(self, false);'
            'let done = translate(&self.container, true);' = 'let done = translate_shader(self, true);'
            'if let Some(dir) = std::env::var_os("LARP_SHADER_SAVE") {' = @'
if let Some(dir) = std::env::var_os("LARP_SHADER_SAVE").filter(|_| {
            std::env::var("LARP_SHADER_SAVE_ONLY").map_or(true, |only| {
                only.split(',').any(|hash| hash.trim().eq_ignore_ascii_case(&self.hash))
            })
        }) {
'@
            "        key: [0; 32],`n" = ''
            "            replaced: true,`n        })" = "            replaced: true,`n            plan: OnceLock::new(),`n        })"
        }
        foreach ($old in $anchors.Keys) {
            if ([regex]::Matches($source, [regex]::Escape($old)).Count -ne 1) { return }
            $source = $source.Replace($old, $anchors[$old])
        }
        # The upstream lease tests construct Shader directly. TranslationKey
        # keeps its own shader/variant pair and the pack shares the full hash.
        $source = $source -replace '(?m)^( +)key: (\[0x[0-9a-f]+; 32\],)$', '$1full_hash: $2'
    }
    return $source
}

function Resolve-LarpTranslationCacheMerge {
    param([string[]]$Paths)

    if ((Invoke-Checked git @('rev-parse', 'MERGE_HEAD')) -cnotin @('9f8facb83dbd13d1b82f31b587c264036778faaf','094c881a408a6ca55327223c7950a80c214c268f')) { return $false }
    $resolved = [ordered]@{}
    foreach ($path in $Paths) {
        $full = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($path)
        $result = Merge-LarpTranslationCacheConflict -Path $path -Text ([IO.File]::ReadAllText($full))
        if (-not $result) { return $false }
        $resolved[$path] = $result
    }
    foreach ($path in $resolved.Keys) {
        $full = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($path)
        [IO.File]::WriteAllText($full, $resolved[$path], [Text.UTF8Encoding]::new($false))
    }
    Invoke-Checked git (@('add', '--') + $Paths) | Out-Host
    return $true
}

function Update-LarpTranslationCacheTestPlan {
    $pipeline = [IO.File]::ReadAllText($ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath('crates/larp-gpu/src/pipeline.rs'))
    if ($pipeline -cnotmatch '(?m)^    plan: OnceLock<Arc<host::Plan>>,\r?$') { return $false }

    $path = 'crates/larp-gpu/src/pipeline/translations.rs'
    $full = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($path)
    $source = [IO.File]::ReadAllText($full).Replace("`r`n", "`n")
    $pattern = '(?ms)^    fn translation\(byte: u8\) -> Arc<Translated> \{.*?^    \}'
    $fixture = [regex]::Matches($source, $pattern)
    if ($fixture.Count -ne 1) { throw 'Cannot identify the reviewed translation-cache test fixture.' }
    if ($fixture[0].Value.Contains('plan: OnceLock::new(),')) { return $false }
    $anchor = "            replaced: false,`n        })"
    if (-not $fixture[0].Value.Contains($anchor)) { throw 'Unexpected translated shader test initializer.' }
    $fixed = $fixture[0].Value.Replace($anchor, "            replaced: false,`n            plan: OnceLock::new(),`n        })")
    [IO.File]::WriteAllText($full, $source.Replace($fixture[0].Value, $fixed), [Text.UTF8Encoding]::new($false))
    Invoke-Checked git @('add', '--', $path) | Out-Host
    return $true
}
