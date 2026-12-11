# Windows Series X profile

These samples reflect the current test installation. Copy them to a separate test runtime or back up the corresponding installed files first. The profile contains settings and launch scripts. Caches, saves, local paths, driver profiles, and DLLs are maintained separately.

| File in this repo | Destination under the runtime root |
| --- | --- |
| [`samples/launch.ps1`](../samples/launch.ps1) | `bin\launch.ps1` |
| [`scripts/setup/configure.ps1`](../scripts/setup/configure.ps1) | `bin\configure.ps1` |
| [`samples/configure.cmd`](../samples/configure.cmd), [`series-x.cmd`](../samples/series-x.cmd), [`series-s.cmd`](../samples/series-s.cmd) | Runtime root |
| [`samples/options.ini`](../samples/options.ini) | `options.ini` |
| [Title settings, DLSS 5 NR, and F9 panel settings](../configuration/installed-profile/) | Copy the three INIs beside the title's generated `settings.ini`, typically under `data\7952987A\` |

Run `configure.cmd` and choose the folder that contains `game_scarlett_master.exe`. The script writes the chosen path to the local `game-dir.txt`. Run `series-x.cmd` to use Series X or `series-s.cmd` for Series S. Pass `-Intro` to keep the intro video. Both wrappers use the same PowerShell launcher. It resets inherited `LARP_*` variables, resolves runtime paths relative to `bin\`, and replaces `logs\play.log` on each launch.

## Active settings

- **Launch options** — 60 FPS cap and the default streaming budget. The cap from `options.ini` takes precedence over F10.
- **Rendering** — DLSS Ray Reconstruction in Quality mode, the Auto Super Resolution fallback preset, and Skodar 4× frame generation. The launcher enables HDR and the MFG unlocker. HDR needs an HDR display with Windows HDR enabled. The installed SR sharpening line is malformed, so the sample omits that override and uses the build default.
- **DLSS 5 NR** — Enabled through `settings.ini`, with the HDR bridge enabled through `dlss5.ini`. The profile leaves the other NR controls at their defaults. [Runtime DLL setup](dlss5.md)
- **Overlay** — Borderless window and the new menu style, with the Picture, Cost, Pipelines, and Submit panels enabled.
- **Performance** — The launcher enables direct graphics-heap uploads, direct buffer-object uploads, and FIFO submission. The upload paths fall back when the hardware or buffer state cannot support them. GPU timing mode disables FIFO submission. [Switch reference](environment-variables.md)
- **Input** — Automatic button prompts, DualSense adaptive triggers, and the trainer input bridge.

The [upstream batch templates](launchers/README.md) offer standalone keyboard/mouse and controller launchers with their own settings. Use the `series-x.cmd` or `series-s.cmd` wrappers above to reproduce this profile.
