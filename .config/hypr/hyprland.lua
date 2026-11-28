-- hyprland.lua -- alkeryn's bspwm-style rice, updated for Hyprland v0.57.2
-- ============================================================================
-- Entry point: config, monitors, env, autostart.
--   require("lua/vars")     -- machine detection + shared constants
--   require("lua/animations") -- animation settings + curves
--   require("lua/autostart") -- startup commands
--   require("lua/rules")    -- window/workspace rules + monitor assignment
--   require("lua/bindings") -- keybindings
--   require("lua/helpers")  -- focus/swap/gap/monitor helpers (used by the two above)
--   require("lua/extensions/bspwm")    -- the bspwm-style tree layout
--
-- Migration from ~/.config/bspwm/bspwmrc + sxhkd.
--
-- Requirements (replaces the X11 stack):
--   hyprpaper hypridle hyprlock waybar dunst grim slurp wl-clipboard cliphist
--   rofi (wayland build) alacritty brightnessctl playerctl pactl ckb-next
--   conky (XWayland) megasync signal-desktop mpd mpDris2
--   python3 python-gobject python-cairo gtk-layer-shell (script-only feedback)
-- ============================================================================

-- Native extras: each compositor revision needs its own binary. Keep the old
-- library available if the package was upgraded without restarting the session.
-- Build/review notes: plugins/hypr_extras/README.md, doc/upgrade-0.57.2.md and
-- doc/upgrade-0.57.1.md.
local extras_dir = os.getenv("HOME") .. "/.config/hypr/plugins/hypr_extras"
local instance = os.getenv("HYPRLAND_INSTANCE_SIGNATURE") or ""
local packaged_plugin = os.getenv("HYPR_EXTRAS_PLUGIN")
if packaged_plugin then
	-- Nix built this immutable library with the session's exact compositor.
	hl.plugin.load(packaged_plugin)
elseif instance:match("^efb50993780079460b0cbed1363e2166a2de1d9f_") then
	-- Never rebuild 0.56.2 with the new headers/sources.
	require("lua/plugins").load(extras_dir .. "/build/hypr_extras.so")
elseif instance:match("^acc1aa0bfd4bd575dcb0f76c35ccf12b660a1ab9_") then
	-- Nor 0.57.1 with 0.57.2 sources or a 0.57.2 binary (its ABI hash differs).
	require("lua/plugins").load(extras_dir .. "/build-0.57.1/hypr_extras.so")
else
	require("lua/plugins").load(extras_dir .. "/build-0.57.2/hypr_extras.so", {
		source_dir = extras_dir,
		target = "hypr_extras",
	})
end

local bspwm = require("lua/extensions/bspwm") -- registers the "lua:bspwm" layout
require("lua/extensions/presel_feedback").setup(bspwm)
hl.layer_rule({
	name = "bspwm-preselection-feedback",
	match = { namespace = "^bspwm-presel-feedback$" },
	no_anim = true,
	blur = false,
})

-- Slurp uses the "selection" namespace. Never retain its border in a closing
-- layer snapshot: grim captures shortly after selection.
hl.layer_rule({
	name = "slurp-selection",
	match = { namespace = "^selection$" },
	no_anim = true,
})

local vars = require("lua/vars")

local PC       = vars.PC
local GAPS     = vars.GAPS
local GAPS_OUT = vars.GAPS_OUT
local BORDER   = vars.BORDER
local M1       = vars.M1
local M2       = vars.M2

-- ---------------------------------------------------------------------------
-- monitors + HDR (tuned on the previous attempt)
-- ---------------------------------------------------------------------------
-- Previous attempt kept the output SDR by default and relied on
-- render:cm_auto_hdr to flip HDR when a fullscreen app requests it -- so the
-- SDR desktop never pays an HDR penalty. supports_hdr/supports_wide_color=1
-- force-enables the EDID capability claims (use -1 = trust EDID if unsure).
-- Fractional scales were rejected on that attempt ("blurry mess"): scale stays
-- 1, xwayland force_zero_scaling + QT_FONT_DPI compensate instead.

-- Blade's high-DPI panel gets an oversized desktop with automatic scaling.
-- Use native pixels on the laptop; leave the main PC's output rules alone.
hl.monitor({ output = "", mode = "preferred", position = "auto", scale = PC == "laptop" and "1" or "auto" })

if PC == "mainpc" then
	hl.monitor({
		output   = M1,
		mode     = "3840x2160",
		position = "0x0",
		scale    = "1",
	})
	hl.monitor({
		output              = M2,
		mode                = "3840x2160@244",
		position            = "3840x0",
		scale               = "1",
		bitdepth            = 10,
		supports_wide_color = 1,
		supports_hdr        = 1,
		-- sdrbrightness = 1.2, -- raise if SDR looks dim under HDR output
	})
end

hl.config({
	render = {
		cm_enabled = true,
		cm_auto_hdr = 1,      -- retain auto-switching for submitted HDR surfaces
		-- hypr_extras restores 0.56 preferred-format feedback: fullscreen alone
		-- no longer advertises HDR while the output is SDR. See doc/hdr_feedback.md.
		-- 1: fullscreen HDR passthrough. Compositing tone-mapped real HDR content
		-- against a wrong target luminance -> grey/washed-out picture.
		-- Known cost: stale frames can appear after closing fullscreen mpv.
		direct_scanout = 1,
		-- cm_fs_passthrough: existed on the old build, gone in v0.56.2 --
		-- cm_auto_hdr + surface-driven metadata cover it.
	},
	xwayland = {
		force_zero_scaling = true, -- with scale 1 + QT_FONT_DPI below
	},
})

-- ---------------------------------------------------------------------------
-- look and feel (bspwmrc parity)
-- ---------------------------------------------------------------------------

hl.config({
	general = {
		gaps_in     = GAPS,
		gaps_out    = GAPS_OUT,
		border_size = BORDER,
		layout      = "lua:bspwm",

		col = {
			-- focused_border_color #bb0000 / normal_border_color #500000
			active_border   = "rgb(bb0000)",
			inactive_border = "rgb(500000)",
		},
		resize_on_border  = false,          -- previous attempt tuning
		allow_tearing     = false,
		no_focus_fallback = true,           -- like bspwm: no focus jump when nothing in direction
	},

	decoration = {
		rounding = 0, -- bspwm look: square corners
		active_opacity   = 1.0,
		inactive_opacity = 1.0,
		-- previous attempt kept picom-like depth: shadow + blur on
		shadow = {
			enabled      = true,
			range        = 4,
			render_power = 3,
			color        = "rgba(1a1a1aee)",
		},
		blur = {
			enabled  = false,
			size     = 3,
			passes   = 1,
			vibrancy = 0.1696,
		},
	},

	input = {
		kb_layout  = "fr",                  -- setxkbmap fr
		kb_options = "lv3:caps_switch",     -- setxkbmap -option lv3:caps_switch
		-- NOTE: the previous attempt had these inverted (75/250); sxhkd used
		-- xset r rate 250 75 = 250 ms delay, 75 repeats/s
		repeat_rate  = 75,
		repeat_delay = 250,
		numlock_by_default = true,          -- numlockx on
		follow_mouse = 2,                   -- previous attempt tuning (was 0 here)
		float_switch_override_focus = 0,
		-- what to focus when the focused window closes:
		--   1 = window under the cursor (the wrong-monitor trap),
		--   2 = most recently focused window of the workspace (bspwm-like).
		-- Empty-workspace refocus prevention requires the hypr_extras plugin.
		focus_on_close = 2,
		sensitivity = PC == "laptop" and 0.6 or 0,
		touchpad = { natural_scroll = PC == "laptop" },
	},

	cursor = {
		no_warps = true,                    -- previous attempt
		default_monitor = PC == "mainpc" and M2 or "",
	},

	misc = {
		-- New tiles/focus demote the covering window, not inherit fullscreen.
		-- bspwm_fullscreen_policy.lua keeps that window's client fullscreen flag set.
		on_focus_under_fullscreen = 2,
		force_default_wallpaper = -1,
		disable_hyprland_logo = false,
		mouse_move_focuses_monitor = false, -- previous attempt
		key_press_enables_dpms = true,      -- wake on key press with dpms off
	},
})

-- hide cursor after 3s on laptop (unclutter -t 3); lives under cursor:,
-- not misc:, in v0.56.2
hl.config({ cursor = { inactive_timeout = PC == "laptop" and 3 or 0 } })

-- Config reload workaround (Hyprland v0.56.2): a reload closes the Lua state and
-- re-registers the layout, but workspaces keep their old layout instance when the
-- layout name is unchanged -- that instance is bound to the dead provider and
-- falls back to a plain grid (windows side by side). See lua/extensions/bspwm.lua: the layout
-- is registered under two names; flip to the one the workspaces are NOT using so
-- they all get a fresh instance. lua/extensions/bspwm.lua restores the session checkpoint
-- before registration, preserving the tree/ratios while targets are reattached.
hl.on("config.reloaded", function()
	local ws  = hl.get_active_workspace()
	local cur = ws and ws.tiled_layout or nil
	if cur == "lua:bspwm" then
		hl.config({ general = { layout = "lua:bspwm_b" } })
	elseif cur == "lua:bspwm_b" then
		hl.config({ general = { layout = "lua:bspwm" } })
	end -- anything else (first start: no workspace yet): keep the configured layout
end)

require("lua/animations") -- animation settings + curves

-- env (from the previous attempt)
hl.env("XCURSOR_SIZE", "24")
hl.env("HYPRCURSOR_SIZE", "24")
hl.env("XCURSOR_THEME", "capitaine-cursors")
-- hyprlock.conf tests for presence; leave this unset on the main PC.
if PC == "laptop" then hl.env("HYPRLOCK_LAPTOP", "1", true) end
-- Blade sets client DPI from its dock state in scripts/laptop_dpi.sh.
if PC == "mainpc" then hl.env("QT_FONT_DPI", "120") end

require("lua/autostart") -- startup commands

-- hyprctl setcursor is superseded by XCURSOR_THEME/XCURSOR_SIZE env above

-- wallpaper: ~/bin/setwall IMAGE MODE (also used by ranger actions 11-17).
-- Generates ~/.config/hypr/hyprpaper.conf on Wayland; hyprpaper starts via autostart.
-- On X11 it uses feh. ~/.fehbg is also saved on Wayland for the next X11 session.

-- Super+a runs hyprlock; on Blade hypridle-laptop.conf also locks before sleep.

-- ---------------------------------------------------------------------------
-- rules + bindings (each in its own module)
-- ---------------------------------------------------------------------------

require("lua/rules")           -- window/workspace rules + monitor->tag assignment
require("lua/bindings")        -- keybindings
require("lua/extensions/floating_focus") -- raise floats on keyboard focus, not just clicks
require("lua/extensions/ueberzug_overlay").setup() -- keep previews behind fullscreen windows
