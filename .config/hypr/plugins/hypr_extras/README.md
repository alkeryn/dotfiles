# hypr_extras

A small native home for changes that the Lua config cannot make. No daemon,
plugin framework, polling, or extra config language. Currently: the focus fix
from [Hyprland PR #12998](https://github.com/hyprwm/Hyprland/pull/12998),
restoring the pre-lock window and monitor after session unlock, preserving
application-chosen initial floating dimensions, and restoring pre-0.57 HDR
preference feedback. Current version: **v0.4.3**, for Hyprland **0.57.2**.
See [the 0.57.2 audit](../../doc/upgrade-0.57.2.md) and
[the 0.57.1 upgrade audit](../../doc/upgrade-0.57.1.md),
[the terminal first-frame sizing fix](../../doc/terminal_initial_size.md), and
[HDR feedback compatibility](../../doc/hdr_feedback.md).

On NixOS, [the shared module](../../../nixos/hyprland.nix) builds and checks the
plugin against its pinned compositor. The Lua config loads `HYPR_EXTRAS_PLUGIN`
directly from the Nix store; no local build directory or login-time build is needed.

**On other installations, automatic first builds, loading, and changed-binary reloading are enabled.**
Startup or `hyprctl reload` builds a missing library; existing binaries are not
rebuilt automatically. Reload picks up changed binaries, leaving unchanged ones
loaded. Live-session validation is still pending. Native plugins can crash the compositor.

## First-use automatic build

The config passes `source_dir` and `target` to `lua/plugins.lua`. If the `.so` is
missing, it starts `scripts/plugin_build.py` asynchronously and does not declare
the plugin yet. This avoids blocking the compositor or exceeding its 1.5-second
Lua config timeout. Startup/reload continues without the plugin until it is ready.

The worker configures CMake with **Clang**, Ninja, Release, and tests disabled;
builds only the requested target with two jobs in `build-0.57.2/.autobuild-hypr_extras`;
and atomically publishes the finished `.so`. It then requests a reload of the
**exact instance that started it**, which loads the normal immutable snapshot.
There is no persistent daemon. Concurrent requests share one build; repeated
requests from the same instance are deduplicated.

Build output and errors: `plugins/hypr_extras/build-0.57.2/hypr_extras.so.build.log`.
The config selects `build-0.57.2/hypr_extras.so` for the new compositor. A still-running
0.56.2 session keeps the existing `build/hypr_extras.so`, and a still-running 0.57.1
session keeps `build-0.57.1/hypr_extras.so`, without rebuilding either.
**Do not overwrite those older binaries with a 0.57.2 build.** Its runtime ABI hash
differs, so a mismatched library would be rejected instead of loaded. Restart
Hyprland to activate the new compositor and plugin together.
Failures do not trigger reload loops: fix the problem, then reload to retry.
Required build dependencies must already be installed; nothing is auto-installed.
An existing but stale/incompatible binary is not automatically rebuilt. Source
changes still require a manual build. `--verify-config` never starts a build.

Other local CMake plugins can opt in with
`load(binary_path, { source_dir = project_dir, target = target_name })`; the target
must produce the requested `.so` filename at the root of its build directory.

## Manual build and check

From `~/.config/hypr` (see the one-time migration note below if the original
build-path library is still loaded directly):

```sh
cmake --fresh -S plugins/hypr_extras -B plugins/hypr_extras/build-0.57.2 -G Ninja
cmake --build plugins/hypr_extras/build-0.57.2
ctest --test-dir plugins/hypr_extras/build-0.57.2 --output-on-failure
hyprctl reload
```

A package update can change the ABI even at the **same Hyprland commit** (for
example, Hyprgraphics 0.7 → 0.8 on 0.57.2). The plugin uses the dependency
versions in Hyprland's generated `version.h`. The `binary_contract` CTest checks
the built `.so`'s ABI hash against the installed executable, so it catches a
stale build even when the commit is unchanged. Before reloading after such an
update, compare `hyprctl -j version` (running session)
with `Hyprland --version-json` (installed executable). If their `abiHash` values
differ, log out and back in rather than loading the rebuilt plugin into the old
session.

Requires Clang, CMake, Ninja, pkg-config, and installed Hyprland development
headers/dependencies. Tests also need Python 3, binutils, and Hyprland debug
symbols for the private unlock callback's call-site check. Clang is the default;
an explicit `-DCMAKE_CXX_COMPILER=...` overrides it. It uses **libstdc++**, matching
the installed GCC-built compositor, not libc++. The plugin itself is built with
Clang; linking GCC's runtime does not mean compiling it with GCC.

Output: `build-0.57.2/hypr_extras.so`. No installation step or background service.
`-DBUILD_TESTING=OFF` omits the test harness.

Supported source target: **Linux x86-64, Hyprland v0.57.2**, commit
`11cbc6c577b84ffb1edf4df3fc5b6128c3ae6947`. The focus module deliberately fails to
compile against an unreviewed revision. The plugin also rejects a runtime ABI
string mismatch before installing hooks. These checks reduce risk; they are not
a guarantee of compiler/ABI compatibility. Recheck and rebuild after upgrades.

## Enable / disable

First start a **separate test session**, using a minimal config (not your full
config's autostart). Find that session's exact instance signature with
`hyprctl instances`. Then, from this config directory:

```sh
# Set this to the DISPOSABLE session's signature, never your daily session.
test_instance='REPLACE_WITH_TEST_SESSION_SIGNATURE'
hyprctl -i "$test_instance" plugin load "$PWD/plugins/hypr_extras/build-0.57.2/hypr_extras.so"
hyprctl -i "$test_instance" plugin list
```

On two outputs, test:

- `follow_mouse = 0`, `2`, and `3`, with `focus_on_close = 2` and
  `mouse_move_focuses_monitor = false`: focus a last window on A, leave the
  cursor on B, and close it. A must stay focused without first activating B.
- Repeat with the cursor over an empty B, floating/fullscreen windows, and
  numbered/named workspaces. Non-empty closes must retain normal candidate focus.
- Open/close a keyboard-interactive layer (e.g. your launcher), including on an
  empty workspace. Last-window restoration must work without cursor fallback.
- Explicit clicks and keyboard monitor/window focus must still work. Ordinary
  pointer motion must still reach clients. `follow_mouse = 1` must stay native.
- Set `mouse_move_focuses_monitor = true`: normal mouse-driven monitor switching
  remains enabled. This is independent of suppressing the close fallback.
- Lock with hyprlock while A's window has focus and the cursor is over B.
  Unlock: both keyboard input and monitor focus must return to A, without first
  focusing B. Repeat with a pinned window and with the window closing while
  locked. An empty workspace must stay unfocused rather than focus under the cursor.
- Unload and load again; test a config reload too.

Unload from that same session with:

```sh
hyprctl -i "$test_instance" plugin unload "$PWD/plugins/hypr_extras/build-0.57.2/hypr_extras.so"
```

The `require("lua/plugins").load(...)` declaration near the start of `hyprland.lua`
enables first-use building, automatic loading, and changed-binary reloading. There is no Lua focus
workaround: without the plugin loaded, Hyprland's native refocus behavior applies.

To disable a config-managed plugin, comment out its declaration and reload.

**One-time migration:** a plugin loaded by the earlier manual `hyprctl plugin load`
commands is not config-owned. Hyprland will not automatically unload that instance
when the declared path changes. Restart Hyprland once to hand ownership to the
config. Alternatively, disable the declaration and reload, manually unload the
original build-path plugin, then re-enable the declaration and reload. Do not
manually load it again. An existing config-owned instance migrates automatically.

### Updating a running session

`lua/plugins.lua` runs the short `scripts/plugin_snapshot.py` helper during config
parsing. It hashes a consistent read of the source `.so` and publishes an immutable
copy under `${XDG_CACHE_HOME:-~/.cache}/hypr/plugin-cache/<name>/<sha256>.so`.
Hyprland loads that cached path, **not** the build output. A changed binary gives
a new declaration: Hyprland unloads the old config-owned library before loading
the new one. Plugin-triggered reloads see the same hash and do nothing, avoiding
loops. There is no watcher, daemon, synchronous IPC, or extra native hook.

Build first, then run `hyprctl reload`. Touching a file without changing its content
does not reload it. The helper rejects missing/non-ELF files, observed concurrent
writes and corrupted cache entries. Config verification without an instance just
checks the ordinary declaration; it does not run the snapshot helper.

Once using snapshots, rebuilding the original output cannot overwrite the mapped
library. Before the first migration, or when using manual loading for tests, build
separately and atomically replace the original instead:

```sh
cmake --fresh -S plugins/hypr_extras -B plugins/hypr_extras/build-next -G Ninja
cmake --build plugins/hypr_extras/build-next
ctest --test-dir plugins/hypr_extras/build-next --output-on-failure
cp plugins/hypr_extras/build-next/hypr_extras.so plugins/hypr_extras/build-0.57.2/hypr_extras.so.new
mv plugins/hypr_extras/build-0.57.2/hypr_extras.so.new plugins/hypr_extras/build-0.57.2/hypr_extras.so
```

Then run `hyprctl reload` **while unlocked**, and check `hyprctl plugin list`.
Unchanged config reloads leave the plugin and its lock snapshot intact. A reload
that replaces the plugin cannot preserve its in-memory pre-lock snapshot.

Older cached versions are intentionally not overwritten or automatically deleted;
other sessions may still use them. Remove `~/.cache/hypr/plugin-cache` (or its
`XDG_CACHE_HOME` equivalent) when Hyprland is stopped if you want to reclaim space.
The helper works for other self-contained plugins too; plugins depending on files
next to their original `.so` need their own packaging.

## Implementation and scope

`src/plugin.cpp` owns lifecycle and ABI validation; `src/hooks.*` owns hook
installation, lookup and rollback; `src/focus.cpp` contains the feature. To add a
future change, add its source to CMake and call its `init`/cleanup from the entry
point. Keep feature policy out of `hooks.*`. No module discovery machinery needed.
`src/geometry.cpp` owns the initial-size/protocol-state feature, with its small
state policy in `src/geometry_policy.hpp`. `src/hdr_feedback.cpp` owns the
preferred-HDR compatibility hook; it has no separate state or cleanup.
There are five hooks total: three focus, one geometry, one HDR feedback.

The focus module uses three native hooks:

1. `CInputManager::refocus`: skip only calls from `CWindow::unmapWindow`,
   `CLayerSurface::onUnmap`, or `CInputManager::refocusLastWindow`, and only when
   `input:follow_mouse != 1`.
2. `CInputManager::mouseMoveUnified`: cover inlined/tail-called versions of the
   same fallback. Real mouse motion (`refocus == false`) is not suppressed.
   The new 0.57 `pointerOnly` argument is forwarded; pointer-only refreshes neither
   get suppressed nor consume pending keyboard-focus restoration. 0.57.2 switches
   `CLayerSurface::onMap` from `simulateMouseMovement` to `refocusPointer`, i.e. to a
   pointer-only refresh, so layer map/unmap no longer perturbs the cursor-floored
   state or triggers the keyboard-focus fallback at all.
3. `CFocusState::rawMonitorFocus`: apply the PR's monitor condition only to the
   direct call from `mouseMoveUnified`. Focus calls from `rawWindowFocus` and
   dispatchers remain untouched, so legitimate clicks still select their monitor.

Caller recognition uses the immediate return address and cached ELF function
bounds. No stack walking, absolute instruction offsets, polling, workspace
round-trips, or copying whole compositor functions. The installed binary has
inlined `refocus()` calls inside `refocusLastWindow()`; hooking only `refocus`
would miss them. `tests/binary_contract.py` checks those call sites in the actual
installed executable, including the separate window-to-monitor focus path.

Session unlock uses the same refocus hooks, not an additional hook or timer.
Native lock events save weak references to the pre-lock window and monitor;
close/removal events invalidate them. Unlock arms a single restoration, consumed
by the session manager's immediately following synchronous `refocus()` **after**
lock-surface cleanup. It restores the saved monitor and asks native window focus
to restore keyboard focus. If the window closed, it clears the stale lock-surface
focus instead. It checks that the protocol is unlocked and leaves `follow_mouse = 1`
native. Locker crashes do not trigger restoration, and re-locking preserves the
original snapshot. Loading mid-lock can only snapshot the focus still known then.

This follows the PR's revised `follow_mouse` policy, not its abandoned
`switch_monitor_on_empty` option. Candidate selection and cleanup remain native.
It does not add the separate `movetoworkspacesilent` fix discussed in the PR's
comments, nor globally ban all automatic refocusing. In particular, selecting a
window with `focus_on_close = 1` is still native behavior; this config uses `2`.

## Initial floating dimensions (v0.3.0)

bspwm saves the client's original X11 rectangle before arranging its tile.
Hyprland already has equivalent **size** storage (`rememberFloatingSize` in
`CLayoutManager::newTarget`), but its initial Wayland configure can replace the
client's natural size with the layout's prediction. The Lua layout predicts the
whole work area. In addition, 0.57.1 and 0.57.2 still advertise all four tiled
edges, even for floats. Alacritty 0.17 / winit 0.30 then ignores Alacritty's
post-creation request for the configured 81x24-cell grid, leaving either winit's
800x600 default or the compositor's predicted work-area size.

The geometry module uses **one** native hook,
`CWaylandBackend::configure()` (replacing the earlier scheduling hook):

- During an ordinary initial configure, replace the input box's size with `0x0`
  (client chooses), before the native backend caches it or records it against a
  configure serial. Remove tiled-edge states. Explicit fullscreen/maximized
  states are not removed and their requested configure sizes are not changed.
- Subsequent configures retain native sizes. Tiled edges are present for mapped
  tiled windows, absent for floating/unmapped windows. Other states stay native.
  Hyprland 0.57 no longer emits the old forced post-map MAXIMIZED hint; the plugin
  does not add it back. Size/configure acknowledgements belong to the Wayland
  backend and now record the same size that the client actually receives.
- The first committed client geometry is saved by the **existing native**
  layout manager before arranging the actual tile. No temporary float-then-tile
  dispatcher, second size cache, app-class table, font formula or delayed resize.
- A floating-state event forces native `sendWindowSize(true)` after placement,
  covering equal-size transitions. Native serial/ack bookkeeping, size rules,
  min/max limits and subsequent user resizing remain authoritative.

The hook adjusts state before native configure's equal-size check. Initial and
map-time sizes differ, so the first tile resize is not accidentally skipped.
Floating-state transitions force a configure even at equal sizes. Native code
still owns coalescing, wire events, serials and acknowledgements. Activation,
fullscreen, maximized, resizing and suspended setters stay unhooked; they do not
change tiled edges themselves.

Weak toplevel records remember whether the constructor advertised tiled edges
(protocol v2+), so v1 clients never receive unsupported states. Expired records
are retired on configure, and do not retain windows. Unload restores the native
unconditional tiled hints without changing geometry; floating listeners are
removed before cleanup. Hooks are revision/ABI-guarded and share the existing
reverse-order rollback path.

### Scope and live checks

This is a **new-window** fix. Already-open tiled windows with incorrect saved
sizes cannot have their original natural size recovered: reopen them, or resize
them once while floating. XWayland and `xdg_popup` are untouched. Native
positioning, constraints, persistent-size overrides and the small equal-size
floating-toggle nudge are unchanged. Applications/toolkits can still choose
different defaults under Wayland and X11. Font/DPI settings are intentionally
not changed; at scale 1, the existing Alacritty 11pt override is only an
approximation of 9pt at Xft.dpi=120.

After building, reload **while unlocked** and verify `hyprctl plugin list` shows
`hypr_extras` v0.4.3. Prefer the disposable-session procedure above. Open **new**
windows for all checks:

1. Open Alacritty directly floating, then separately tiled and switch it to
   floating (`Super+d`). On the same output with the same font/config, their
   client dimensions should agree, rather than 800x600 versus a work-area size.
   Use `hyprctl -j activewindow` / `hyprctl -j clients` to inspect `size`; do not
   compare animated intermediate frames or count borders as client pixels.
2. Change the terminal's configured columns/lines and open another float: its
   initial dimensions should follow the grid. `alacritty -vv` logs cell metrics
   and initial dimensions. Repeat with another native Wayland application.
3. Resize a float manually, tile it (`Super+s`), float it again: it must retain
   the manual size. Test multiple windows, workspaces and outputs.
4. Exercise explicit floating `size` rules, size-limited dialogs, fullscreen and
   maximized transitions, and ordinary XWayland clients. None should be forced
   to a generic terminal size or have their fullscreen requests suppressed.
5. Reload/unload/reload the plugin with windows open; close windows before
   unloading too. Existing sizes must not be reset. Recheck close/unlock focus.

## Pre-0.57 HDR preference feedback (v0.4.2)

`CMonitor::getAutoHDRImageDescription()` now returns **`std::nullopt`**, letting
its native caller use the monitor's current image description. An SDR monitor
therefore advertises SDR even to fullscreen windows; an HDR/ICC-configured monitor
still advertises its actual profile. This removes only 0.57's unsolicited
fullscreen HDR preference, not HDR capability or submitted-surface detection.

`render:cm_auto_hdr = 1` stays enabled. No app lists, `no_auto_hdr` rules, renderer
hook, forced SDR profile, or monitor mode change is added. `quirks:prefer_hdr`
(including its gamescope exception), explicit HDR output, and colour-management
protocol capabilities remain native. Unload restores the original helper through
the shared hook registry.

Exit fullscreen before reloading while unlocked, then re-enter it; reopen apps
that cached their old output format. The hook does not forcibly reset existing
HDR surfaces. Apps that require an advertised HDR preference may now stay SDR,
just as before 0.57. An app explicitly submitting HDR-encoded SDR content can
still trigger auto-HDR. See [the detailed notes](../../doc/hdr_feedback.md).

## Validation status

Rechecked on **0.57.2**: Release and ASan/UBSan builds, all three CTest suites
(including the installed binary's call sites and private unlock callback), all
config Python/Lua/LuaJIT suites, and config verification for both machine profiles
pass. The actual desktop/trampolines remain untested in this sandbox. The coverage
below still applies; the v0.4.1 tests also model initial wire/cache/ack agreement,
the first-tile equal-size guard, and check inert-backend argument forwarding.


- Clang build succeeds; the actual `.so` loads into the isolated test executable.
  Both Release and AddressSanitizer/UndefinedBehaviorSanitizer builds pass.
- Tests exercise the real replacement functions and ELF caller matching against
  native-shaped fixture functions, with mocked config/trampoline services.
  Coverage includes all follow-mouse modes, inline calls, argument forwarding,
  preserved explicit focus/candidates, ABI/symbol failures, partial-install
  rollback, and reverse-order unload/reload. Unlock tests cover all follow-mouse
  modes, pinned/closed/expired windows, focus changes during lock, re-locking,
  disconnected monitors, pending-work cleanup and the still-locked safety guard.
- Installed-executable call-site checks and config verification pass. Config-side
  reload tests cover stable/changed declarations, reload-loop convergence, quoting,
  immutable snapshots, concurrent publication and helper failures. Build tests
  cover missing/existing outputs, Clang selection, failed-build retry, deduplicated
  jobs, cross-session builds and exact-instance reloads. A real clean first-use
  build also passed, using a stub reload command rather than a live compositor.
- Geometry: Release and ASan/UBSan builds pass. The state-policy cross product
  covers initial/later, mapped/unmapped, tiled/floating, protocol v1/v2,
  fullscreen/maximized and unrelated states, plus repeated/coalesced calls. A
  lifecycle model covers first-map size capture and manual float-size retention.
  The real plugin harness covers the new hook's inert-backend forwarding,
  missing/ambiguous symbols, fourth-hook install failure, reverse unload and
  listener cleanup. Installed-executable checks verify native configure-to-setSize
  and subsequent ack recording, plus untouched protocol state scheduling.
  These are mocks/policy tests, **not an end-to-end Wayland size negotiation**.
  All 43 config Python tests, all Lua suites under Lua and LuaJIT, and isolated
  config verification also pass with v0.4.3 sources.
- HDR feedback: the actual replacement returns a disengaged optional and bypasses
  the original unsolicited offer. A caller model checks SDR/HDR/EDID/ICC fallback,
  repeated queries, forced-HDR and no-monitor paths. Five-hook install/create
  failure rollback, native behavior after unload, and replacement after reload
  pass. Installed-binary checks confirm the out-of-line preference helper and
  independent native `isHDR()` detection. These do not test actual display modes.
- **Real trampoline installation and desktop behavior still need a live test.**
  The disposable headless attempt in this sandbox aborted at
  `CBackend::create() failed!`, before plugin initialization. Neither the actual
  hooks nor a running desktop were exercised by that attempt.
