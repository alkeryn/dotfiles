# Desktop scripts

`~/bin` should be on `PATH` (the shell config already does this). `display_session`
checks the current environment when a command runs, preferring Wayland over an
Xwayland `DISPLAY`. No backend is selected in a headless shell.

* **Clipboard:** `clipboard copy [MIME]` reads stdin; `clipboard paste [MIME]`
  writes stdout without adding a newline. Install `wl-clipboard` on Wayland or
  `xclip` on X11. For example, `clipboard copy image/png < shot.png` and
  `clipboard paste image/png > copy.png`. `clipic`, `clipout`, `clipshare`,
  `qread`, `qrshow`, `ocread`, and ranger's `yb` use the same helper. Use
  `clipshare image/png` to request an image explicitly.
* **Locking and DPI:** `lock` and `blurlock` run the configured `hyprlock` on
  Wayland; `dock` uses the Hyprland laptop DPI script. Their X11 paths still
  use `i3lock` and `xrdb` respectively.
* **Virtual webcam:** `ffscreen [monitor [W:H]]` still writes to `/dev/video2`
  (requires `v4l2loopback`). It uses `ffmpeg`/`xrandr` on X11 or `wf-recorder`
  on compositors supporting screencopy. On Hyprland the index is zero-based
  in `hyprctl -j monitors` order (requires `jq`); Wayland also accepts an
  output name, e.g. `ffscreen DP-1 1280:720`.
* **Window tools:** `xev` runs `wev` on Wayland. `getname` lists Hyprland
  window titles and classes (`hyprctl` + `jq`); on X11 it still uses `xprop`
  to pick a window. `nspawn` forwards the current display sockets.
  `xwal each mpv FILE` and `xwal each gif FILE` use `mpvpaper` on Wayland
  compositors with layer-shell support.

`sxhkdrestart`, the old `lockimg` feh canvas generator, arbitrary X11 window
embedding in `xwal`, and the archived `bin/etc/old` scripts are X11-specific.
The clipboard step in `revshell` is unchanged.

Run `bash bin/tests/display_scripts.sh` for a smoke test with stubbed backends
(no graphical session required).
