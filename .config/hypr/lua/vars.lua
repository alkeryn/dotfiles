-- vars.lua -- machine detection + shared constants
-- ============================================================================
-- Module: returns the shared state table used by helpers/rules/bindings.
-- PC comes from ~/bin/wpc, just like bspwmrc.
-- ============================================================================

local M = {}

do
	-- Source wpc in Bash: executing it alone cannot export variables back to Lua.
	local pipe = assert(io.popen([=[bash --noprofile --norc -c '
		source "$HOME/bin/wpc" >/dev/null && printf "%s\n" "$PC"
	']=], "r"), "vars.lua: could not start Bash to source wpc")
	local pc = pipe:read("*l")
	-- Hyprland uses SA_NOCLDWAIT, so pclose can return ECHILD even on success.
	-- The shell prints PC only if sourcing wpc succeeded; validate that output.
	pipe:close()
	assert(pc == "mainpc" or pc == "laptop",
		"vars.lua: wpc failed or did not set PC to mainpc/laptop")
	M.PC = pc
end

M.GAPS_OUT   = M.PC == "mainpc" and 8 or 12   -- bspwm window_gap
M.GAPS       = M.GAPS_OUT / 2                  -- inner gaps meet between tiles
M.BORDER     = M.PC == "mainpc" and 1 or 2    -- bspwm border_width
M.FLOAT_STEP = M.PC == "mainpc" and 20 or 40

-- monitor names from the hyprland-branch attempt (real hardware)
-- left: HDMI-A-2 (4K), main: DP-4 (4K@244, 10bit, HDR)
M.M1 = "HDMI-A-2"   -- left:      tags 1-4
M.M2 = "DP-4"       -- main:      tags 5-10

-- Native Alacritty doesn't use Xft.dpi. Expand Blade's size at launch,
-- not when registering the binding, so docking doesn't require a reload.
M.terminal = M.PC == "laptop" and "alacritty --option font.size=${BLADE_TERMINAL_PT:-14.0625}"
	or "alacritty --option font.size=11"

return M
