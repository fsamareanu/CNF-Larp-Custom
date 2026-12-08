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
