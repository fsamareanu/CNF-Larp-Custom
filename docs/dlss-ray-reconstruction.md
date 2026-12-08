# DLSS Ray Reconstruction

Choose DLSS-RR under Upscaler in F10. NVIDIA NGX Feature 13 needs a compatible device, driver and the separately supplied nvngx_dlssd.dll in the model directory. Preset F is the default. Ordinary DLSS uses the independent Super Resolution preset, M by default.

The renderer uses the title's validated depth, motion vectors and camera with matched G-buffer guides. The enhanced guides include the half-resolution reflection hit-distance snapshot, analytic specular motion, depth-aware Toksvig filtering and the environment BRDF. Disable those optional guides for a basic RR comparison. Reflection history, post-blur and shadow filter overrides are experimental. Start with the original denoisers for a baseline.

When guides are temporarily absent, the SR feature handles stock frames while the RR feature keeps its own lifetime and resets history after gaps. If denoisers were already changed, the dispatch reports failure and restores the stock denoisers before fallback. F10 changes persist. Launcher overrides seed the initial menu choice at process start.

Source: Rickestrickster fd57ece24c0cdc07cedf6851964406d573a682c2 (GPL-3.0-or-later). The resource matching and shared NGX interfaces use the validated integration and retain attribution to the earlier DropItLikeItsHot port.
