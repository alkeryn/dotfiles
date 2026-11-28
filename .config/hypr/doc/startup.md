# Startup and display troubleshooting

## Startup commands

[`lua/autostart.lua`](../lua/autostart.lua) registers commands on
`hyprland.start`. Loading or reloading the config does not relaunch these apps.

Enabled on both machine profiles:

- `hypridle` (on Blade, `hypridle-laptop.conf` locks before suspend, not at login)
- `hyprpaper` and the Quickshell bar
- Xresources loading with `xrdb`
- MPD restart followed by `mpDris2`
- `nm-applet`

`ckb-next -b` and Signal also start on `mainpc`. Signal is manual on Blade.
Dunst, the clipboard watcher, standalone Conky, and MEGAsync remain commented out.

## Blade: NixOS login

With the dotfiles and Blade's own `~/.config/nixos/hardware-configuration.nix` in place:

```sh
sudo nixos-rebuild boot -I nixos-config="$HOME/.config/nixos/laptop.nix" && sudo reboot
```

On boot, greetd logs `alkeryn` into Hyprland on tty7 without a password. Locking
still requires a password; logging out returns to the greeter. If startup fails,
use tty1 to inspect `journalctl -b -u greetd`, or boot the previous generation.

Both NixOS profiles use [the same Hyprland pin](../../nixos/hyprland.nix).
After login, `hyprctl version` should report 0.57.2 and `hyprctl plugin list`
should show `hypr_extras` 0.4.3.

### Blade: stale Signal runtime cannot load the Mesa driver

Launching Signal reproduced the crash without opening or tiling a terminal.
The failing executable was Signal **7.80.0**: its process loaded glibc **2.40**,
which lacks the `GLIBC_ABI_GNU2_TLS` version required by the system Mesa
**26.1.8** `libgallium`. The later GDK `Broken pipe` reports a lost display
connection, not the original loader failure.

[`laptop.nix`](../../nixos/laptop.nix) already installs Signal from the host
nixpkgs (8.35.0 at Blade's reported `5b31ff946309` revision), not from the
Hyprland pin. From a normal login shell, compare the launchers before running
either one:

```sh
type -a signal-desktop
readlink -f "$(command -v signal-desktop)"
readlink -f /run/current-system/sw/bin/signal-desktop
```

If the system path points to the current package, fully quit any old Signal
instance and launch `/run/current-system/sw/bin/signal-desktop` directly. If
that works, remove or update the **shadowing launcher** (check user profiles,
shell aliases and user `.desktop` files). If the system path is itself stale or
missing, rebuild and boot the laptop profile first. Keep `~/.config/Signal`;
there is no need to replace glibc, change Mesa, or change the compositor pin.

### Renderer diagnostics if the system copy still triggers a crash

In Blade's 0.57.2 report, `CHyprOpenGLImpl::begin + 0x6b0` is the return address
of the assertion at `src/render/OpenGL.cpp:745`: GL reported a graphics reset
before Hyprland drew the next frame. EGL also reported a DMA-BUF import failure
and a native-fence export failure. The trace does not identify the GPU that
reset or establish that tiling, HDR, or the plugin caused it.

The laptop loads `amdgpu` in the initrd. Its greetd session selects the 680M
first in hybrid mode, or NVIDIA first if its eDP connector is connected. Both
cards stay in the list for dock outputs. With just one card or an explicit
`AQ_DRM_DEVICES`, the launcher leaves device selection alone. This is a
cold-start mitigation, not recovery from an already lost GL context.

At 22.14 s the 680M logged `Not enough memory for command submission!`.
Linux 6.18.65 reports this when `amdgpu_cs_parser_bos()` returns `-ENOMEM`;
it does not report the submitting process or prove a system OOM. If the crash
recurs with the verified system Signal, check the requested GPU order and
collect kernel messages from the affected boot (`-b -1` for the previous one):

```sh
printenv AQ_DRM_DEVICES
ls -l /dev/dri/by-path/*-card
journalctl -k -b --no-pager -g 'amdgpu|NVRM: Xid|GPU reset|ring .*timeout|page fault'
```

## Blade: client sizing at 1×

The old bspwm session didn't magnify the framebuffer. Its `autostart` and
`redo` scripts merged `Xft.dpi: 150` over the shared 120 DPI; with more than
one output `bin/dock` requested 96 DPI. The scripts also published the legacy
`rofi.font: sans-serif bold 30` X resource. Polybar's height was specified in pixels.

[`laptop_dpi.sh`](../scripts/laptop_dpi.sh) restores the X resources at login,
reload and dock/undock. Native Qt gets `QT_FONT_DPI` (150 or 96). For native
GTK the script sets the laptop user's `org.gnome.desktop.interface`
`text-scaling-factor` to `150/96 = 1.5625` or `1.0`; this is a persistent dconf
preference, not a second output scale. To remove that preference after retiring
the script, run `dconf reset /org/gnome/desktop/interface/text-scaling-factor`.

Alacritty's [X11 backend in winit](https://github.com/rust-windowing/winit/blob/v0.30.12/src/platform_impl/linux/x11/util/randr.rs)
uses `Xft.dpi / 96`, but native Wayland sees output scale 1. The terminal
bindings therefore request `9 × 150/96 = 14.0625` points undocked, or the
original 9 points docked. Quickshell keeps its 35-pixel laptop bar. No
framebuffer, workspace, or screenshot is rescaled.

Rofi 2.x doesn't read `rofi.font` from Xresources, even on X11. The bspwm
shortcuts left the font to Rofi, but the Hyprland shortcuts turned that unused
resource into an explicit `-font` override. The larger font also made every
list row taller. The bindings now leave the font and geometry to Rofi on both
profiles. To compare backends with the same rows and theme on Blade, run
`seq 20 | rofi -x11 -dmenu`, then `seq 20 | rofi -dmenu` in Hyprland.

Press **Super+Escape**, then open a **new** terminal and restart apps that read
DPI only at launch. `hyprctl monitors` should show scale 1, and `xrdb -query |
grep Xft.dpi` should show 150 (one output) or 96 (multiple outputs). Apps with
their own zoom or font policy may not follow desktop DPI.

## Signal's small text at login (mainpc)

The installed Signal wrapper forces `--ozone-platform=x11`, so Signal uses
XWayland. Its initial scaling can depend on the Xresources DPI available when
Electron starts. `QT_FONT_DPI` does not configure Electron.

The original config launched Signal before loading Xresources. Restarting Signal
after the resources were loaded would explain the return to normal text size.
The main PC uses the shared `Xft.dpi: 120`; Blade applies the override above.

Xrdb and Signal retain **separate exec calls**, now ordered by completion rather
than merely by invocation. `hl.exec_cmd` is asynchronous and provides no process
completion callback in this version. The xrdb shell therefore notifies Lua over
Hyprland IPC after xrdb exits successfully:

```lua
hl.exec_cmd([[xrdb -merge "$HOME/.Xresources" && hyprctl eval 'require("lua/autostart").after_xresources()']])
```

The module's `after_xresources()` callback launches Signal separately:

```lua
hl.exec_cmd("signal-desktop")
```

Signal is not part of the xrdb shell command. The `&&` gates only the completion
notification; Signal's own exec cannot occur until that notification reaches
Lua. `hyprctl` inherits the compositor instance environment. Resolving the
callback through `require` also allows a pending completion to reach the current
module if the config reloads while xrdb is running. A module-local guard ignores
repeated callbacks within the same Lua state.

This avoids arbitrary delays, polling, and blocking the compositor with
`os.execute` or a synchronous pipe read (XWayland may need the compositor's event
loop to make progress). Other startup apps remain independent. No forced zoom
or backend change is added.

If xrdb or its IPC notification fails, Signal does not autostart. Check the
command's error output and Xresources, then launch Signal manually after fixing
the failure.

To inspect the live settings:

```sh
xrdb -query | grep Xft.dpi
```

For a manual check on Blade, press **Super+Escape** to reapply the profile,
then fully quit Signal and reopen it. Merging just `~/.Xresources` would put
Blade back at the main PC's 120 DPI.

The callback now provides that completion ordering automatically at startup.
The visual result still needs confirmation in a fresh live session.

## Tiled terminal looks less transparent until reload

There is no monitor-specific terminal opacity rule in this config. In Hyprland
0.56.2, ordinary tiled windows can use a cached background blur, while floating
windows normally sample the live scene. A stale startup background in that cache
can resemble different opacity or the wrong wallpaper. Reloading invalidates
cached blur, which fits the reported symptom; this has not been visually
confirmed in the sandbox.

[`lua/rules.lua`](../lua/rules.lua) supplies the targeted workaround:

```lua
hl.window_rule({
    name  = "alacritty-live-blur",
    match = { class = "(?i)^(alacritty|floating)$", float = false },
    xray  = false,
})
```

The explicit per-window `xray = false` bypasses the tiled background cache.
Global `decoration.blur.xray = false` alone does not do so in this version.

The rule covers tiled Alacritty windows on either monitor, including a terminal
started with `--class floating` and subsequently tiled. It preserves blur and
the terminal's own opacity. Floating windows, other apps, wallpaper selection,
and monitor/HDR settings are unchanged. No automatic reload is scheduled.

Live blur can cost more GPU work than cached blur. Other apps retain their
normal optimization. The monocle module already uses live blur for its tiles;
Alacritty now also retains live blur when returning to ordinary tiling.
Remove the `alacritty-live-blur` rule to revert this workaround.

## Validation

Run from `~/.config/hypr`:

```sh
python3 tests/autostart_test.py
lua tests/rules_test.lua
luajit tests/rules_test.lua
Hyprland --verify-config -c "$HOME/.config/hypr/hyprland.lua"
```

The startup test executes the configured shell command with stub xrdb/IPC
clients, then evaluates its actual Lua callback against a mock `hl` API. It
checks deferred launch, success/failure ordering, Signal's separate exec,
duplicate callbacks, reload while completion is pending, both machine profiles,
and no launch during config loading. It does not contact the real IPC socket.
The rules test checks the blur workaround's scope, not GPU output.

The sandbox cannot access the live compositor, X server, or installed
`~/bin/wpc`. Offline native config validation therefore uses an isolated HOME
with a fixture `bin/wpc` for each machine profile.

On the desktop:

1. Reload once with **Super+Escape** to apply the terminal rule.
2. At the next fresh login, check Signal's initial text size before restarting it.
3. Open a terminal on the left monitor and toggle tiled/floating without a reload.
4. Compare both monitors and check whether reloading still changes the background
   visible through the terminal.
