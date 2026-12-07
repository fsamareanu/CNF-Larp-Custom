# DLSS Ray Reconstruction

Set `LARP_UPSCALER=dlss-rr` before launch, or choose `dlss-rr` as the upscaler in
F10 when the environment variable is unset. Put `nvngx_dlssd.dll` alongside
`nvngx_dlss.dll` in the NGX model folder. The model folder is `LARP_DLSS_PATH`
when set, otherwise `dlss` next to `larp.exe` if it exists.

RR uses the driver's NGX path for upscaling and denoising. Frame generation
continues to use the backend set by `LARP_FG_BACKEND`. During menus and loading,
DLSS Super Resolution supplies the picture when the game's camera or G-buffer
guides are missing. An NGX RR failure falls back to Super Resolution for the
rest of the run. The title's denoising passes stay enabled. Set
`LARP_DLSS_RR_PRESET` to `d`, `e`, or `f` to override the default preset.

Check `play.log` for `Ray Reconstruction available`, then
`DLSS Ray Reconstruction: first successful NGX evaluation` in gameplay.
The availability line only confirms that NGX reported support.

Ported from [DropItLikeItsHot by ParkerMcI / RicerBoy](https://github.com/RicerBoy/DropItLikeItsHot/commit/5e7292bb73a159731933d811bf557787719bd534),
including that project's G-buffer capture and guide decode. GPL-3.0-or-later.
