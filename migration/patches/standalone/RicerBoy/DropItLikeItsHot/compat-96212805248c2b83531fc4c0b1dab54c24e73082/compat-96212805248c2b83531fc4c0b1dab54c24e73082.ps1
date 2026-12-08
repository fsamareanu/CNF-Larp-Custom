Apply-ReviewedForkPatch (Join-Path $MigrationRoot 'patches/standalone/RicerBoy/DropItLikeItsHot/compat-96212805248c2b83531fc4c0b1dab54c24e73082/compat-96212805248c2b83531fc4c0b1dab54c24e73082.patch') -Adapt {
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
