@{
            Index = @'
100644 0bcb61c8f9144b1cb0e742ccd60133e00ee65deb 1	crates/larp-gpu/src/dlssfg.rs
100644 2312a5894f3361dd6e6ce65246327a8969a95ccd 2	crates/larp-gpu/src/dlssfg.rs
100644 15342145fcb7f11e834d9017b9e57ab3a8c53e9b 3	crates/larp-gpu/src/dlssfg.rs
100644 3bd9fda093f37c792e0f007bed466dc43d6208d3 1	crates/larp-gpu/src/fsrfg.rs
100644 2411dd2d35e4bf3521e776727f0f91a0c374cb39 2	crates/larp-gpu/src/fsrfg.rs
100644 d3d5bd97630cec0c6fc9049634d45bc7ab59bac1 3	crates/larp-gpu/src/fsrfg.rs
100644 ada3f1c02c673a4394db9c6f7f6702a21718db78 1	crates/larp-gpu/src/mvfg.hlsl
100644 a9077984e04e907aebb0d3f0caf1077a2125e006 2	crates/larp-gpu/src/mvfg.hlsl
100644 3047f817c5732c63e9ee4b96de66255663da36e9 3	crates/larp-gpu/src/mvfg.hlsl
100644 bbf71ffd419ebeef38d7f050218273d367951640 1	crates/larp-gpu/src/mvfg.rs
100644 8b51c1a1a5459aaf970892fb74d3a6be6b5e436f 2	crates/larp-gpu/src/mvfg.rs
100644 31e9197a32dd1d587331ea85faf273a3bba2a55b 3	crates/larp-gpu/src/mvfg.rs
100644 83b80c08f0c5f0b9a850a3a3072677b278e5c694 1	crates/larp-gpu/src/planes.rs
100644 2f144ce2cb565eb16633074f478003c4adae9e33 2	crates/larp-gpu/src/planes.rs
100644 85255bb1dd8075ef19031d6aa55835d6a16271c2 3	crates/larp-gpu/src/planes.rs
'@
            Patch = @'
diff --git a/crates/larp-gpu/src/mvfg.hlsl b/crates/larp-gpu/src/mvfg.hlsl
index a907798..dfff76d 100644
--- a/crates/larp-gpu/src/mvfg.hlsl
+++ b/crates/larp-gpu/src/mvfg.hlsl
@@ -253,7 +253,7 @@ float4 out_of(float3 c, float a)
 {
     if ((flags & F_HDR) != 0u)
         return float4(pq_decode(c / 255.0), a);
-    return float4(saturate(c / 255.0), a / 255.0);
+    return float4(saturate(c / 255.0), saturate(a / 255.0));
 }
 // is a texel next to this one clearly nearer than zP? (a background sample taken right beside something nearer
 // carries its color: soft edges)
'@
            Reason = 'Keep #1142 color-space transport and linear compositing, and take the MVFG output alpha clamp.'
        }
