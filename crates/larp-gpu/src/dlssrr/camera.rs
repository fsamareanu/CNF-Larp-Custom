type M4 = [[f64; 4]; 4];

#[derive(Clone, Copy)]
pub(crate) struct CameraFrame {
    pub world_to_view: [[f32; 4]; 4],
    pub view_to_clip: [[f32; 4]; 4],
    pub cam_right: [f32; 3],
    pub cam_up: [f32; 3],
    pub cam_back: [f32; 3],
    pub inv_sx: f32,
    pub inv_sy: f32,
    pub near: f32,
    pub far: f32,
    pub depth_inverted: bool,
    pub(crate) cam_pos: [f64; 3],
    pub(crate) from_world_f64: M4,
    pub(crate) to_clip_f64: M4,
}

impl CameraFrame {
    /// Camera-relative transform (in `f64`, cast to `f32`) taking a point expressed
    /// as an offset from `self`'s camera origin (`P_world - self.cam_pos`) into
    /// `prev`'s unjittered clip space. Avoids large-world-coordinate cancellation.
    pub(crate) fn cam_rel_to_prev_clip(&self, prev: &CameraFrame) -> [[f32; 4]; 4] {
        let d = [
            self.cam_pos[0] - prev.cam_pos[0],
            self.cam_pos[1] - prev.cam_pos[1],
            self.cam_pos[2] - prev.cam_pos[2],
        ];
        let pf = &prev.from_world_f64;
        // Row-vector transform: `(rel + d) * prev_rot`.
        let rel_to_prev_view: M4 = [
            [pf[0][0], pf[0][1], pf[0][2], 0.0],
            [pf[1][0], pf[1][1], pf[1][2], 0.0],
            [pf[2][0], pf[2][1], pf[2][2], 0.0],
            [
                d[0] * pf[0][0] + d[1] * pf[1][0] + d[2] * pf[2][0],
                d[0] * pf[0][1] + d[1] * pf[1][1] + d[2] * pf[2][1],
                d[0] * pf[0][2] + d[1] * pf[1][2] + d[2] * pf[2][2],
                1.0,
            ],
        ];
        std::array::from_fn(|i| {
            std::array::from_fn(|j| {
                (0..4)
                    .map(|k| rel_to_prev_view[i][k] * prev.to_clip_f64[k][j])
                    .sum::<f64>() as f32
            })
        })
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn previous_view_preserves_small_motion_at_large_world_coordinates() {
        let identity =
            std::array::from_fn(|i| std::array::from_fn(|j| f64::from(u8::from(i == j))));
        let view = |x| CameraFrame {
            world_to_view: [[0.0; 4]; 4],
            view_to_clip: [[0.0; 4]; 4],
            cam_right: [1.0, 0.0, 0.0],
            cam_up: [0.0, 1.0, 0.0],
            cam_back: [0.0, 0.0, 1.0],
            inv_sx: 1.0,
            inv_sy: 1.0,
            near: 0.1,
            far: 10000.0,
            depth_inverted: true,
            cam_pos: [x, 0.0, 0.0],
            from_world_f64: identity,
            to_clip_f64: identity,
        };
        let previous = view(1_000_000.0);
        let current = view(1_000_000.01);
        assert!((current.cam_rel_to_prev_clip(&previous)[3][0] - 0.01).abs() < 1e-6);
    }
}
