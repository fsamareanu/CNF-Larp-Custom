#[cfg(test)]
mod hdr_encode_additional_tests {
    use super::*;

    #[test]
    fn hdr_overlay_scrgb_lut_matches_scalar_for_all_channels_and_preserves_pitch() {
        let width = 256u32;
        let height = 2u32;
        let pixels = (0..512).map(|i| [i as u8, (255 - i % 256) as u8, (i * 17) as u8]).collect();
        let picture = Picture { width, height, pixels, rgba: None };
        let pitch = width as usize * 8 + 256;
        let mut buf = vec![0xA5u8; pitch * height as usize];
        let scalar = |v: u8| {
            let c = f32::from(v) / 255.0;
            half(if c <= 0.04045 { c / 12.92 } else { ((c + 0.055) / 1.055).powf(2.4) })
        };
        unsafe { encode_with_pq(&picture, Texel::Rgba16f, None, buf.as_mut_ptr(), pitch) };
        for (y, row) in buf.chunks_exact(pitch).enumerate() {
            for (x, texel) in row[..width as usize * 8].chunks_exact(8).enumerate() {
                let [r, g, b] = picture.pixels[y * width as usize + x];
                let expected = [scalar(r), scalar(g), scalar(b), half(1.0)];
                for (bytes, want) in texel.chunks_exact(2).zip(expected) {
                    assert_eq!(u16::from_le_bytes(bytes.try_into().unwrap()), want);
                }
            }
            assert!(row[width as usize * 8..].iter().all(|&v| v == 0xA5));
        }
    }

    #[test]
    fn hdr_overlay_pq_cache_is_per_encode_and_sdr_is_unchanged() {
        let picture = Picture { width: 4, height: 1, pixels: vec![[255, 255, 255], [255, 255, 255], [18, 20, 24], [255, 255, 255]], rgba: None };
        let mut buf = [0xA5u8; 256];
        let mut previous_white = None;
        for white in [Some(80.0), Some(200.0), None] {
            unsafe { encode_with_pq(&picture, Texel::Rgb10a2, white, buf.as_mut_ptr(), 256) };
            for (bytes, &rgb) in buf[..16].chunks_exact(4).zip(&picture.pixels) {
                let [r, g, b] = rgb;
                let ten = |v: u8| u32::from(v) * 1023 / 255;
                let expected = white.map_or_else(|| ten(r) | ten(g) << 10 | ten(b) << 20 | 3 << 30,
                    |nits| crate::hdr::pq_word(rgb, nits));
                assert_eq!(u32::from_le_bytes(bytes.try_into().unwrap()), expected);
            }
            let first = u32::from_le_bytes(buf[..4].try_into().unwrap());
            if let Some(old) = previous_white { assert_ne!(first, old); }
            previous_white = white.map(|_| first);
            assert!(buf[16..].iter().all(|&v| v == 0xA5));
        }
        for texel in [Texel::Rgba8, Texel::Bgra8] {
            unsafe { encode_with_pq(&picture, texel, None, buf.as_mut_ptr(), 256) };
            for (bytes, &[r, g, b]) in buf[..16].chunks_exact(4).zip(&picture.pixels) {
                assert_eq!(bytes, if texel == Texel::Rgba8 { [r, g, b, 255] } else { [b, g, r, 255] });
            }
            assert!(buf[16..].iter().all(|&v| v == 0xA5));
        }
    }
}
