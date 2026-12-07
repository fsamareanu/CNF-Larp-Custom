# Targeted ports: retain LARP's current architecture and reviewed fork provenance.
function Apply-ReviewedForkPatch {
    param([string]$Patch, [scriptblock]$Adapt)
    $tmp = [IO.Path]::GetTempFileName()
    try {
        $text = [IO.File]::ReadAllText($Patch).Replace("`r`n", "`n")
        if ($Adapt) { $text = & $Adapt $text }
        [IO.File]::WriteAllText($tmp, $text, [Text.UTF8Encoding]::new($false))
        Invoke-Checked git @('apply', '--cached', '--check', '-C1', $tmp) | Out-Host
        Invoke-Checked git @('apply', '--cached', '-C1', $tmp) | Out-Host
        $changed = @(Invoke-Checked git @('diff', '--cached', '--name-only'))
        if ($changed.Count -eq 0) { throw "No changes from $Patch" }
        Invoke-Checked git (@('restore', '--worktree', '--') + $changed) | Out-Host
    } finally { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue }
}

function Invoke-SelectedForkPorts {
    param([string[]]$GitIdentity, [string]$MigrationRoot, $Audit, [hashtable]$ForkHeads, [hashtable]$ReviewedHeads)
    $gpu = 'crates/larp-gpu/src'
    $ids = @{
        'HDR10 PQ' = 'fork-c1b903f36dedec2bd14ef5f8d8454bbbc4148a52'; PR197 = 'fork-pr-197'
        PR108 = 'fork-pr-108'; '9621280' = 'fork-96212805248c2b83531fc4c0b1dab54c24e73082'
    }
    foreach ($item in @('HDR10 PQ', 'PR197', 'PR108', '9621280')) {
        if (-not (Test-LarpRetainIntegration $ids[$item] $Audit $GitIdentity $MigrationRoot)) { continue }
        if ($item -match '^PR(197|108)$') {
            $number = [int]$Matches[1]
            if ($ForkHeads[$number] -cne $ReviewedHeads[$number]) {
                throw "Fork PR #$number changed to $($ForkHeads[$number]); refresh its targeted port before building."
            }
        }
        Write-Host "Porting selected fork change: $item"
        try {
            switch ($item) {
                'HDR10 PQ' {
                    Apply-ReviewedForkPatch (Join-Path $MigrationRoot 'ports\RicerBoy-DropItLikeItsHot-commit-c1b903f36dedec2bd14ef5f8d8454bbbc4148a52.patch')
                    $source = 'c1b903f36dedec2bd14ef5f8d8454bbbc4148a52'
                }
                'PR197' {
                    # Upstream already normalizes shape keys and device SRV/UAV entry points.
                    # Normalize the direct mip entry before view_of too. Preserve upstream
                    # unknown dimensions and existing SRV/MS and console-tail policy.
                    Edit-LarpSource "$gpu/descriptor.rs" 'fn normalize_placed_desc(unordered:' 'pub(crate) fn normalize_placed_desc(unordered:'
                    $old = @'
    let (resource, desc) = unsafe { (resource.read_unaligned(), desc.read_unaligned()) };
    view_of(&resource, &desc, slot, false);
'@
                    $new = @'
    let (resource, desc) = unsafe { (resource.read_unaligned(), desc.read_unaligned()) };
    let resource = crate::resource::placed_desc_key(&resource);
    let desc = crate::descriptor::normalize_placed_desc(false, &desc);
    view_of(&resource, &desc, slot, false);
'@
                    Edit-LarpSource "$gpu/mips.rs" $old $new
                    $source = 'f61a37457a3fa3777116da026d520c2f98a3f360'
                }
                'PR108' {
                    $method = @'
    /// (#86) Whether the draws colour what a depth pass already drew: a target, not blended,
    /// depth tested equal (or equal-or-nearer either way round) and not written. Dropped while
    /// its pipeline is made, such an object keeps its silhouette in depth and reads black.
    pub(crate) fn over_depth(&self) -> bool {
        self.targets.NumRenderTargets > 0
            && !self.blend.RenderTarget[0].BlendEnable.as_bool()
            && self.depth_format != DXGI_FORMAT_UNKNOWN
            && self.depth.DepthEnable.as_bool()
            && self.depth.DepthWriteMask == D3D12_DEPTH_WRITE_MASK_ZERO
            && matches!(
                self.depth.DepthFunc,
                D3D12_COMPARISON_FUNC_EQUAL | D3D12_COMPARISON_FUNC_LESS_EQUAL | D3D12_COMPARISON_FUNC_GREATER_EQUAL
            )
    }
'@
                    Edit-LarpSource "$gpu/pipeline/host.rs" 'impl GraphicsState {' ("impl GraphicsState {`n" + $method + "`n")
                    $test = @'
#[cfg(test)]
mod colour_first_tests {
    use super::*;
    /// (#86) Only an unblended colour draw that tests depth equal or nearer without writing it
    /// colours what a depth pass drew.
    #[test]
    fn a_colour_pass_over_depth_is_told_apart() {
        let mut g = GraphicsState::default();
        g.targets.NumRenderTargets = 1;
        g.targets.RTFormats[0] = DXGI_FORMAT_R8G8B8A8_UNORM;
        g.depth_format = DXGI_FORMAT_D32_FLOAT;
        assert!(!g.over_depth(), "writes depth");
        g.depth.DepthWriteMask = D3D12_DEPTH_WRITE_MASK_ZERO;
        assert!(!g.over_depth(), "tests less");
        for func in [D3D12_COMPARISON_FUNC_EQUAL, D3D12_COMPARISON_FUNC_LESS_EQUAL, D3D12_COMPARISON_FUNC_GREATER_EQUAL] {
            g.depth.DepthFunc = func;
            assert!(g.over_depth());
        }
        g.blend.RenderTarget[0].BlendEnable = true.into();
        assert!(!g.over_depth(), "blended");
        g.blend.RenderTarget[0].BlendEnable = false.into();
        g.depth.DepthEnable = false.into();
        assert!(!g.over_depth(), "no depth test");
        g.depth.DepthEnable = true.into();
        g.targets.NumRenderTargets = 0;
        assert!(!g.over_depth(), "a depth pass itself");
    }
}
'@
                    Add-LarpSource "$gpu/pipeline/host.rs" $test
                    # LARP's lasting path bypasses multi-drop but retains its existing
                    # wait implementation. Do not classify quad variants as lasting.
                    $old = @'
        self.computes()
            || self.shaders.iter().any(|s| crate::draw::BAKE_PIXEL_SHADERS.contains(&s.hash.as_str()))
'@
                    $new = @'
        self.computes()
            || self.shaders.iter().any(|s| crate::draw::BAKE_PIXEL_SHADERS.contains(&s.hash.as_str()))
            || (self.base.is_none() && colour_first() && self.graphics.as_ref().is_some_and(|g| g.over_depth()))
'@
                    Edit-LarpSource "$gpu/pipeline/make.rs" $old $new
                    Add-LarpSource "$gpu/pipeline/make.rs" @'
/// Opt-in: avoid budget-dropping a colour pass after its depth prepass.
fn colour_first() -> bool {
    static ON: std::sync::OnceLock<bool> = std::sync::OnceLock::new();
    *ON.get_or_init(|| std::env::var("LARP_COLOUR_FIRST").is_ok_and(|v| v.trim() == "1"))
}
'@
                    $source = 'd5c3a192b7ebe4310fbd692a92304dd2d1267daa'
                }
                '9621280' {
                    Apply-ReviewedForkPatch (Join-Path $MigrationRoot 'ports\RicerBoy-DropItLikeItsHot-commit-96212805248c2b83531fc4c0b1dab54c24e73082.patch') -Adapt {
                        param([string]$Text)
                        $cache = Get-Content -LiteralPath "$gpu/shader_cache.rs" -Raw
                        $hostFloat = '        hash.update(&larp_shader::emit::host_float_bits().to_le_bytes());'
                        if (-not $cache.Contains($hostFloat)) { return $Text }
                        $cacheHeader = "@@ -74,6 +74,9 @@ fn build() -> &'static [u8; 32] {"
                        $waveContext = '         hash.update(&[u8::from(larp_shader::emit::host_uses_wave32())]);'
                        if ($Text.IndexOf($cacheHeader) -ne $Text.LastIndexOf($cacheHeader) -or -not $Text.Contains($cacheHeader) -or
                            $Text.IndexOf($waveContext) -ne $Text.LastIndexOf($waveContext) -or -not $Text.Contains($waveContext)) {
                            throw 'Unexpected conservative shader-cache patch context.'
                        }
                        $Text = $Text.Replace($cacheHeader, $cacheHeader.Replace('-74,6 +74,9','-74,7 +74,10'))
                        $Text = $Text.Replace($waveContext, ($waveContext + "`n " + $hostFloat))
                        $exportBefore = 'pub use lower::{host_uses_wave32, set_host_max_wave};'
                        $exportAfter = 'pub use lower::{host_uses_wave32, pin_droppable, set_host_max_wave, set_host_min_wave};'
                        $hostFloatExport = 'pub use lower::{host_float_bits, host_uses_wave32, set_host_max_wave, set_host_nvidia};'
                        $emit = Get-Content -LiteralPath 'crates/larp-shader/src/emit/mod.rs' -Raw
                        if (-not $emit.Contains($hostFloatExport) -or -not $Text.Contains("-$exportBefore`n+$exportAfter")) {
                            throw 'Unexpected conservative shader exports.'
                        }
                        return $Text.Replace("-$exportBefore`n+$exportAfter", "-$hostFloatExport`n+pub use lower::{host_float_bits, host_uses_wave32, pin_droppable, set_host_max_wave, set_host_min_wave, set_host_nvidia};")
                    }
                    Edit-LarpSource "$gpu/host.rs" '            larp_shader::emit::set_host_max_wave(o1.WaveLaneCountMax);' ("            larp_shader::emit::set_host_min_wave(o1.WaveLaneCountMin);`n            larp_shader::emit::set_host_max_wave(o1.WaveLaneCountMax);")
                    $source = '96212805248c2b83531fc4c0b1dab54c24e73082'
                }
            }
            if (@(Invoke-Checked git @('ls-files', '-u')).Count -ne 0) { throw 'Unmerged index entries remain' }
            Invoke-Checked git @('diff', '--cached', '--check') | Out-Host
            Invoke-Checked git ($GitIdentity + @('commit', '-m', "Port DropItLikeItsHot $item", '-m', "Adapted from RicerBoy/DropItLikeItsHot@$source (GPL-3.0-or-later).")) | Out-Host
        } catch {
            $portError = $_
            Invoke-LarpLoggedCommand git @('diff', '--cached', '--stat')
            Invoke-Checked git @('reset', '--hard', 'HEAD') | Out-Host
            throw "Could not port $item. No build or install attempted. $portError"
        }
    }
}
