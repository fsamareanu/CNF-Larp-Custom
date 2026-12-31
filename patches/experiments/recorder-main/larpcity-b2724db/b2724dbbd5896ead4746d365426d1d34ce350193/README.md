# Packed grass pilot

[Upstream merge b2724dbb](https://git.larpcity.xyz/larpcity/larp/commit/b2724dbbd5896ead4746d365426d1d34ce350193)
incorporates work from Me/Darner 083688187608433365736c58fd603f5b1119bbeb
and TrustNo1/Darner #1386. The review endpoints were unavailable.
source.patch is the unmodified first-parent diff. Apply only
compat-01d42d5/integration.patch after the shared table baseline.
Input tree 0dce4ff72edc3df04f3196b36946edde78bee130.
Output tree 5560a1eab524d0054cc9560a970d87b15b09a949.
The bridge places the override in the existing Safe Mode list, omits
an empty override from the merge and tests that strict mode disables it.

Use LARP_PACKED_GRASS=1 in the isolated fixture user.env only.
Unset for control. Keep separate warm manifests and shader caches.
Only two exact mesh and pixel pairs are eligible on supported NVIDIA
devices with native barycentrics. The packed varyings originate as half
pairs. Pixel interpolation changes, so check grass edges and movement
against control and verify the paired pipeline creation log before
crediting any timing change. Leave this outside the default stack.

Eleven locked tests passed across the packed_grass filters in
larp-shader and larp-gpu, the pipeline_sources integration suite
and strict_alone_is_safe_too in larp. No full regression or live install.
