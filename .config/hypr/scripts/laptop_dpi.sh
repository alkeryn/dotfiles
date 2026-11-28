#!/usr/bin/env bash
# Port bspwm/scripts/{autostart,redo} and ~/bin/dock. Keep monitor scale at 1.
set -euo pipefail

# A dock can emit several monitor events. Read the *current* topology after
# taking the lock so a delayed startup/hotplug job cannot restore stale DPI.
exec 9>"${XDG_RUNTIME_DIR:?}/hypr/${HYPRLAND_INSTANCE_SIGNATURE:?}/laptop-dpi.lock"
flock 9
# At very early login the list may still be empty: start undocked until the
# first monitor.added event rather than losing the startup completion callback.
outputs=$(hyprctl -j monitors | jq -er 'if type == "array" then length else error("invalid monitor list") end')
if (( outputs > 1 )); then
    dpi=96
    gtk_factor=1.0
    terminal_pt=9.0
else
    dpi=150
    gtk_factor=1.5625       # 150 / 96; text, not the output buffer
    terminal_pt=14.0625     # Alacritty's 9pt times winit's old Xft.dpi / 96
fi

# Native Wayland clients don't read Xresources. GTK's desktop text setting
# avoids multiplying Xft.dpi a second time in GTK clients using XWayland.
dconf write /org/gnome/desktop/interface/text-scaling-factor "$gtk_factor"
hyprctl eval "hl.env('QT_FONT_DPI', '$dpi', true); hl.env('BLADE_TERMINAL_PT', '$terminal_pt', true)"

# Publish the base resources and the overrides in one request. On first
# login, autostart only launches Signal once this merge has succeeded.
{ cat "$HOME/.Xresources" && printf '\nXft.dpi: %s\nrofi.font: sans-serif bold 30\n' "$dpi"; } | xrdb -merge
