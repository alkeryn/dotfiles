"""Run with python3 tests/autostart_test.py; no compositor/X server/apps needed."""

import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest


CONFIG_DIR = Path(__file__).resolve().parents[1]
LUA_FIXTURE = r'''
package.loaded["lua/vars"] = { PC = os.getenv("TEST_PC") }
local events, commands = {}, {}
hl = {
    on = function(name, callback) events[name] = callback end,
    get_monitors = function() return {{name = "eDP-1"}} end,
    exec_cmd = function(command) commands[#commands + 1] = command end,
}
require("lua/autostart")
assert(#commands == 0, "loading/reloading config must not launch apps")
assert(events["hyprland.start"], "missing startup handler")
local event = events[os.getenv("TEST_EVENT")]
if event then event() end
local callback = os.getenv("TEST_CALLBACK")
if callback and callback ~= "" then
    commands = {}
    if os.getenv("TEST_RELOAD") == "1" then
        -- The config can reload while xrdb runs. IPC must resolve the current module.
        package.loaded["lua/autostart"] = nil
        require("lua/autostart")
        assert(#commands == 0, "reload must not launch apps")
    end
    local complete = assert((loadstring or load)(callback))
    complete()
    complete() -- repeated completion in the same Lua state must be harmless
end
for _, command in ipairs(commands) do io.write(command, "\n") end
'''


class AutostartTest(unittest.TestCase):
    def commands(self, pc, callback="", reload=False, event="hyprland.start"):
        result = subprocess.run(
            ["lua", "-e", LUA_FIXTURE], cwd=CONFIG_DIR,
            env={**os.environ, "TEST_PC": pc, "TEST_CALLBACK": callback,
                 "TEST_RELOAD": "1" if reload else "0", "TEST_EVENT": event},
            text=True, capture_output=True, check=True, timeout=10,
        )
        return result.stdout.splitlines()

    def run_xrdb(self, command, status=0, outputs=1):
        # Execute the real configured shell command, but never real X/IPC clients.
        with tempfile.TemporaryDirectory(prefix="hypr startup '") as temp_dir:
            home = Path(temp_dir)
            bin_dir = home / "bin"
            bin_dir.mkdir()
            (home / ".Xresources").write_text("Xft.dpi: 120\n")
            (home / ".config").mkdir()
            (home / ".config/hypr").symlink_to(CONFIG_DIR)
            (home / "hypr/test-session").mkdir(parents=True)
            stubs = {
                "xrdb": '''#!/bin/sh
[ "$1" = -merge ] || exit 91
if [ "$#" = 2 ]; then
    [ "$2" = "$HOME/.Xresources" ] || exit 91
else
    [ -e "$HOME/gtk-ready" ] && [ -e "$HOME/qt-ready" ] || exit 91
    cat > "$HOME/merged"
    grep -Fx 'Xft.dpi: 120' "$HOME/merged" >/dev/null || exit 91
    grep -Fx 'rofi.font: sans-serif bold 30' "$HOME/merged" >/dev/null || exit 91
    [ "$(grep '^Xft.dpi:' "$HOME/merged" | tail -1)" = "Xft.dpi: $EXPECT_DPI" ] || exit 91
fi
printf 'xrdb-start\\n'
sleep 0.05
[ "$XRDB_STATUS" = 0 ] || exit "$XRDB_STATUS"
: > "$HOME/dpi-ready"
printf 'xrdb-ready\\n'
''',
                "hyprctl": '''#!/bin/sh
if [ "$*" = '-j monitors' ]; then printf '%s' "$MONITORS"; exit; fi
[ "$#" = 2 ] && [ "$1" = eval ] || exit 92
case "$2" in
    hl.env*) [ "$2" = "hl.env('QT_FONT_DPI', '$EXPECT_DPI', true); hl.env('BLADE_TERMINAL_PT', '$EXPECT_PT', true)" ] || exit 92; touch "$HOME/qt-ready"; exit;;
esac
[ -f "$HOME/dpi-ready" ] || exit 93
printf '%s' "$2" > "$HOME/callback"
printf 'callback\\n'
''',
                "dconf": '''#!/bin/sh
[ "$*" = "write /org/gnome/desktop/interface/text-scaling-factor $EXPECT_GTK" ] && touch "$HOME/gtk-ready"
''',
                "signal-desktop": '''#!/bin/sh
printf 'Signal must be launched by Lua, not the xrdb shell' >&2
exit 94
''',
            }
            for name, content in stubs.items():
                path = bin_dir / name
                path.write_text(content)
                path.chmod(0o755)
            result = subprocess.run(
                ["/bin/sh", "-c", command],
                env={**os.environ, "HOME": str(home),
                     "PATH": f"{bin_dir}:/usr/bin:/bin", "XRDB_STATUS": str(status),
                     "XDG_RUNTIME_DIR": str(home), "HYPRLAND_INSTANCE_SIGNATURE": "test-session",
                     "MONITORS": json.dumps([{}] * outputs),
                     "EXPECT_DPI": "96" if outputs > 1 else "150",
                     "EXPECT_PT": "9.0" if outputs > 1 else "14.0625",
                     "EXPECT_GTK": "1.0" if outputs > 1 else "1.5625"},
                text=True, capture_output=True, timeout=10,
            )
            callback_path = home / "callback"
            callback = callback_path.read_text() if callback_path.exists() else None
            return result, callback

    def test_only_mainpc_requests_signal_after_xrdb(self):
        for pc in ("mainpc", "laptop"):
            with self.subTest(pc=pc):
                commands = self.commands(pc)
                resource_commands = [cmd for cmd in commands if "after_xresources" in cmd]
                self.assertEqual(len(resource_commands), 1 if pc == "mainpc" else 0)
                self.assertFalse(any("signal-desktop" in cmd for cmd in commands))
                self.assertEqual("ckb-next -b" in commands, pc == "mainpc")
                idle = [cmd for cmd in commands if cmd.startswith("hypridle")]
                self.assertEqual(idle, ['hypridle -c "$HOME/.config/hypr/hypridle-laptop.conf"'
                                        if pc == "laptop" else "hypridle"])
                self.assertEqual(commands.count("hyprpaper"), 1)
                self.assertIn("nm-applet --indicator" if pc == "laptop" else "nm-applet", commands)

    def test_success_launches_signal_in_its_own_exec_even_after_pending_reload(self):
        command = next(cmd for cmd in self.commands("mainpc") if "after_xresources" in cmd)
        result, callback = self.run_xrdb(command)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout.splitlines(), ["xrdb-start", "xrdb-ready", "callback"])
        self.assertTrue(callback)
        for reload in (False, True):
            self.assertEqual(self.commands("mainpc", callback, reload), ["signal-desktop"])
            # Even a pending callback from the old laptop config must be harmless.
            self.assertEqual(self.commands("laptop", callback, reload), [])

    def test_laptop_start_before_outputs_sets_dpi_without_signal(self):
        command, = [cmd for cmd in self.commands("laptop") if "laptop_dpi.sh" in cmd]
        result, callback = self.run_xrdb(command, outputs=0)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout.splitlines(), ["xrdb-start", "xrdb-ready"])
        self.assertIsNone(callback)

    def test_laptop_hotplug_and_reload_refresh_sizes_without_signal(self):
        for event, outputs in (("monitor.added", 2), ("monitor.removed", 1), ("config.reloaded", 2)):
            with self.subTest(event=event):
                self.assertEqual(self.commands("mainpc", event=event), [])
                command, = self.commands("laptop", event=event)
                result, callback = self.run_xrdb(command, outputs=outputs)
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertIsNone(callback)

    def test_xrdb_failure_does_not_notify_or_launch_signal(self):
        for pc in ("mainpc", "laptop"):
            with self.subTest(pc=pc):
                resource = "laptop_dpi.sh" if pc == "laptop" else "after_xresources"
                command = next(cmd for cmd in self.commands(pc) if resource in cmd)
                result, callback = self.run_xrdb(command, status=7)
                self.assertEqual(result.returncode, 7, result.stderr)
                self.assertEqual(result.stdout.splitlines(), ["xrdb-start"])
                self.assertIsNone(callback)


if __name__ == "__main__":
    unittest.main()
