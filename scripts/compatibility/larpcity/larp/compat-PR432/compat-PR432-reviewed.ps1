@{
            Index = @'
100644 53763bb8e5387ce8fe8797e0772283092bea3444 1	crates/larp-shader/src/emit/by_hash.rs
100644 e63b9129c7d296dc37236fffd929dfcd321f358e 2	crates/larp-shader/src/emit/by_hash.rs
100644 3a7ecc1deb1f389d590dfe1c3b1dc54fb82c43f2 3	crates/larp-shader/src/emit/by_hash.rs
100644 d04461b69e3149eae3e4533d851849d941340a27 1	crates/larp-shader/src/emit/by_hash/whole.rs
100644 ff77b26dea18cf5b09441fd8ea090522f50f2b96 2	crates/larp-shader/src/emit/by_hash/whole.rs
100644 8c7efcafccc12841387802d6956d38fad6afdc5a 3	crates/larp-shader/src/emit/by_hash/whole.rs
'@
            Reason = 'Preserve upstream shader rules and tests while moving the tiled shadow programs to the exact translation.'
            Patch = @'
diff --git a/crates/larp-shader/src/emit/by_hash.rs b/crates/larp-shader/src/emit/by_hash.rs
index e63b912..04f406b 100644
--- a/crates/larp-shader/src/emit/by_hash.rs
+++ b/crates/larp-shader/src/emit/by_hash.rs
@@ -416,6 +416,28 @@ pub(super) fn current_lowering() -> Lowering {
 /// another form with it and stays as it was.
 pub(super) const STRIPPED_GONE: &[u64] = include!("by_hash/stripped_gone.rs");
 
+/// Programs of [`STRIPPED_GONE`] whose stripped forms also leave out the cautious half of the
+/// stall guard (`ir::loops_open`): the tiled shadow programs, which keep skips to it and fall
+/// to the approximate local-waves form with them (5 each in the first three). Their marks already end every loop
+/// of a region for a wave with no lane left. Keyed by hash so that the water program the guard
+/// was written for (CS_TransmissionVolumetrics_Tiled, dark 8 x 8 slabs without it) keeps it.
+pub(super) const LOOPS_OPEN: &[u64] = &[
+    0xd7db57731ada919b, // CS_ShadowRenderTiledCascadesAlphaPPPC
+    0xb4b0427232707598, // CS_ShadowRenderTiledMiscHairPPPC
+    0xabd7a22106898c66, // CS_ShadowRenderTiledMiscHairAlphaPPPC
+    0xf133e35efed2a48a, // CS_ShadowRenderTiledCascadesAlphaCBPPPC
+    0x20b78ee12ecdb57d, // CS_ShadowRenderTiledCascadesCBPPPC
+    0xce79e9eba7ae0348, // CS_ShadowRenderTiledCascadesPPPC
+    0xfa0bd10a35bfef3c, // CS_ShadowRenderTiledMiscAlphaPPPC
+    0x922e1d0ee1e19a85, // CS_ShadowRenderTiledCascadesAlphaCB
+    0xbe6ce5d849d51127, // CS_ShadowRenderTiledCascadesCB
+];
+
+/// Whether the program in `c` is one of [`LOOPS_OPEN`].
+pub(super) fn loops_open(c: &Container) -> bool {
+    LOOPS_OPEN.contains(&hash(c))
+}
+
 /// Whether the program in `c` is one of [`STRIPPED_GONE`].
 pub(super) fn stripped_gone(c: &Container) -> bool {
     stripped_gone_of(hash(c))
@@ -621,3 +643,48 @@ mod tests {
         }
     }
 }
+
+#[cfg(test)]
+mod loops_open_tests {
+    use super::{LOOPS_OPEN, stripped_gone_of};
+
+    /// The nine tiled shadow programs that leave the cautious stall guard out.
+    const SHADOWS: [u64; 9] = [
+        0xd7db57731ada919b,
+        0xb4b0427232707598,
+        0xabd7a22106898c66,
+        0xf133e35efed2a48a,
+        0x20b78ee12ecdb57d,
+        0xce79e9eba7ae0348,
+        0xfa0bd10a35bfef3c,
+        0x922e1d0ee1e19a85,
+        0xbe6ce5d849d51127,
+    ];
+
+    /// CS_TV_Tiled, the water program the cautious guard was written for.
+    const WATER: u64 = 0x5dc3b25986622949;
+
+    #[test]
+    fn the_table_holds_the_nine_shadow_programs_and_nothing_else() {
+        let mut table = LOOPS_OPEN.to_vec();
+        table.sort_unstable();
+        let mut shadows = SHADOWS.to_vec();
+        shadows.sort_unstable();
+        assert_eq!(table, shadows);
+    }
+
+    #[test]
+    fn every_shadow_program_is_also_stripped_gone() {
+        // The table only narrows STRIPPED_GONE: a program outside it never reaches the guard.
+        for h in SHADOWS {
+            assert!(stripped_gone_of(h), "{h:#018x}");
+        }
+    }
+
+    #[test]
+    fn the_water_program_keeps_the_cautious_guard() {
+        // It is stripped like the shadows, so only this table keeps the guard on for it.
+        assert!(stripped_gone_of(WATER));
+        assert!(!LOOPS_OPEN.contains(&WATER));
+    }
+}
diff --git a/crates/larp-shader/src/emit/by_hash/whole.rs b/crates/larp-shader/src/emit/by_hash/whole.rs
index ff77b26..76891f3 100644
--- a/crates/larp-shader/src/emit/by_hash/whole.rs
+++ b/crates/larp-shader/src/emit/by_hash/whole.rs
@@ -36,58 +36,6 @@
     // 0x7b90).
     (0xbc76_c37f_9fa3_672b, Rule::WaveWide),
     (0x12b0_005a_30bc_18a9, Rule::WaveWide),
-    // The tiled shadow programs (`CS_ShadowRenderTiled*_9945271c`). A thread group is one
-    // tile of the tile list (8 x 16 or 16 x 16 threads: two or four console waves); the code
-    // steers the filtering of a wave's block of pixels by what its 64 lanes hold together,
-    // HLSL's wave operations expanded by the console compiler (addresses of the first of
-    // each kind, in f133e35efed2a48a unless named; each program repeats them per cascade):
-    // - "every lane's three weights are 1.0": `v_cmp_eq_f32` x 3, `s_and_b64`,
-    //   `s_xor_b64 .., exec`, `s_bcnt1_i32_b64` and `s_cselect_b32 .., 0, 1` (0x19c8-0x1a34),
-    //   a scalar that later opens a path for the whole wave (`s_cbranch_vccz` at 0x1eb4); in
-    //   fa0bd10a35bfef3c the count is branched on at once (0x1764-0x179c);
-    // - "every lane holds the first lane's value": `v_readfirstlane_b32`, `v_cmp_eq_f32`,
-    //   `s_xor_b64 .., exec`, `s_bcnt1_i32_b64`, `s_cbranch_scc0` (0x38b8-0x38cc; 0x2554 in
-    //   20b78ee12ecdb57d): unless they do, all the wave's lanes take the wide filter, whose
-    //   result replaces the narrow one's also in the lanes that agreed (0x38d0-0x3ff8);
-    // - "some lane's sample is below 0": `v_cmp_gt_f32`, `s_bcnt1_i32_b64 .., vcc`,
-    //   `s_cbranch_scc0` (0x5c58-0x5c64; 0x40b8 in ce79e9eba7ae0348, 0x42ac in
-    //   fa0bd10a35bfef3c) around code that every lane left in EXEC then runs;
-    // - the wave's least and greatest depth ratio: `v_min_f32` / `v_max_f32` rows,
-    //   `v_permlanex16_b32`, `v_readlane_b32` at lanes 32 and 0 (0x15a74-0x15b1c; 0x11118 in
-    //   20b78ee12ecdb57d), compared to pick one path for the wave;
-    // - "some lane has it set": `s_bcnt1_i32_b64 .., vcc` and `s_cbranch_scc0` before the
-    //   wave's first lane sets bit 14 of the tile's word (0x2949c-0x2957c; 0xf7a8 in
-    //   ce79e9eba7ae0348).
-    // A half-wave deciding these for its 32 lanes gives the two halves of a block different
-    // filters. Not every lane reaches them (pixels off the target are masked at 0x164, lanes
-    // outside a cascade inside its code), and the console waves of a group branch on them
-    // each for itself, so the halves cannot meet at a group barrier either.
-    (0xf133e35efed2a48a, Rule::LanePairs), // CS_ShadowRenderTiledCascadesAlphaCBPPPC
-    (0x20b78ee12ecdb57d, Rule::LanePairs), // CS_ShadowRenderTiledCascadesCBPPPC
-    (0xce79e9eba7ae0348, Rule::LanePairs), // CS_ShadowRenderTiledCascadesPPPC
-    (0xfa0bd10a35bfef3c, Rule::LanePairs), // CS_ShadowRenderTiledMiscAlphaPPPC
-    // The same family without the PPPC paths: CascadesAlphaCB (922e1d0ee1e19a85) and CascadesCB
-    // (be6ce5d849d51127). Like the four above: 8 x 16 threads (two console waves), each lane
-    // two pixels of the tile ([v1,v0] and [v20,v0] in 922e), no LDS, no `s_barrier`, the
-    // waves' only shared store the first lane's tile word. Their wave-wide values are the same
-    // kinds, at the first cascade's copy (922e; be6c):
-    // - "every lane's three weights are 1.0": `v_cmp_eq_f32 .., 1.0` x 3 to
-    //   `s_cselect_b32 s18, 0, 1` (0x1864-0x18c8), made a mask at 0x18e8 and branched on at
-    //   0x1d58 (`s_cbranch_vccz`); be6c, like 20b78ee12ecdb57d, has none;
-    // - "every lane holds the first lane's value": 0x3620-0x3634, the wide filter after it
-    //   0x3638-0x3d60 (only the shadow factor; the colour comes after, 0x3ddc-0x3dec);
-    //   0x2420-0x2434 and 0x2438-0x2b48;
-    // - "some lane's sample is below 0": 0x59a0-0x59ac; 0x47f0-0x47fc;
-    // - the wave's least and greatest depth ratio: 0xace8-0xad98 (`v_readlane_b32` at lanes 32
-    //   and 0, 0xad28-0xad90); 0x8980-0x8a30. It decides whether the second pixel's filter
-    //   (0xae9c-0x14ac8) runs;
-    // - "some lane has it set" before the first lane sets bit 14 of the tile's word:
-    //   0x14ae0-0x14b14, the store at 0x14bc0; 0x11540-0x11574, 0x11620.
-    // Their other first-lane reads are of the tile's record (0x58-0x120 in both), of the
-    // tile's flag loaded at the tile's scalar coordinates (0xae20-0xae84; 0x8ab8-0x8b1c) and
-    // of values made of scalars (0x268, 0x670, 0x3d84; be6c 0x64c, 0x1380, 0x13a4, 0x1de0).
-    (0x922e1d0ee1e19a85, Rule::LanePairs), // CS_ShadowRenderTiledCascadesAlphaCB
-    (0xbe6ce5d849d51127, Rule::LanePairs), // CS_ShadowRenderTiledCascadesCB
     // CS_ProjDecalResolve_Vectorized (64 x 1 x 1: an 8 x 8 pixel tile). 0x398: s80 is the
     // number of lanes inside the target (`s_bcnt1_i32_b64` of EXEC after the bounds test).
     // Each round of the decal loop (0x1c30) takes the lowest decal of every lane's own mask
'@
        }
