-- niri-anim-widget: one diamond-cluster glyph in the bar for the niri
-- animation switcher. The click menu lists every preset in the
-- animations folder with the running one checked; picking one points
-- current_animation.kdl at it through niri-anim-set.sh, which keeps the
-- OSD notification the switcher is known for. The cycle button and any
-- keybind keep working: the list and the checked row refresh in the
-- background, so a preset changed outside the menu is never stale, and
-- the glyph repaints only when the running preset actually changes.

local host = require("otter.host")
local timer = require("otter.timer")
local process = require("otter.process")
local theme = require("otter.theme")
-- Granted by the fs: capability in plugin.toml; missing it is not an
-- error, the poll below then covers the refresh.
local fs_ok, fs = pcall(require, "otter.fs")
if not fs_ok then fs = nil end

local log = require("otter.log")

local ANIM_DIR = "/home/cannonball/.config/niri/animations"
local SET_SCRIPT = "/home/cannonball/.local/bin/niri-anim-set.sh"
-- U+2756 cluster of diamonds: monochrome in the UI fonts, so the theme
-- colour applies. (U+2728 sparkles renders from Noto Color Emoji, which
-- ignores the fill colour entirely and cannot follow a theme swap;
-- U+2605 falls back to a filled rectangle here.)
local GLYPH = "\226\157\150"
local GLYPH_SIZE = 14            -- sized so the diamond cluster's ink
                                 -- stays inside the icon slot and
                                 -- matches the neighbouring icons'
                                 -- weight
local SLOT = 16                  -- fixed icon slot; text width of the
                                 -- emoji-range glyph over-reports its
                                 -- advance and left dead air on the right
-- Measured ink width of the glyph at GLYPH_SIZE, in pixels; the slot
-- centres this so the glyph sits in the middle of its own air.
local INK_W = 13

local presets = {}               -- preset names, directory order
local active = nil               -- name of the linked preset
local busy = false

-- One shell call answers both questions: which preset the link points
-- at, and every preset that exists. The sandbox has no file access, so
-- the listing rides the same spawn the counters use elsewhere.
local LIST = [[
d="]] .. ANIM_DIR .. [["
[ -d "$d" ] || exit 1
act=$(readlink -f "$d/current_animation.kdl" 2>/dev/null)
act=${act##*/}; act=${act%.kdl}
printf 'ACTIVE %s\n' "$act"
for f in "$d"/*.kdl; do
  b=${f##*/}
  [ "$b" = "current_animation.kdl" ] && continue
  printf '%s\n' "${b%.kdl}"
done
]]

local last_sig = ""

local function refresh()
    if busy then return end
    busy = true
    process.spawn({ "sh", "-c", LIST }, function(code, out)
        busy = false
        if code ~= 0 or not out then return end
        local list, act = {}, nil
        for line in out:gmatch("[^\n]+") do
            local tag, name = line:match("^(ACTIVE)%s+(.+)$")
            if tag then act = name else list[#list + 1] = line end
        end
        local sig = (act or "") .. "|" .. table.concat(list, ",")
        if sig == last_sig then return end
        last_sig = sig
        presets, active = list, act
        log.info("niri-anim: " .. #list .. " presets, active " .. tostring(act))
        host.redraw()
    end)
end

-- "shader-colour-distance" becomes "Shader colour distance" for the menu.
local function pretty(n)
    return (n:gsub("[-_]", " "):gsub("^%l", string.upper))
end

-- Fetch the listing at load so the first click already has it, and keep
-- it fresh in the background so a preset changed by the cycle button or
-- a keybind is never stale in the menu.
refresh()
-- Hear about preset changes through the file watch so an idle widget
-- costs no wakeup; the slow poll stays as the fallback for setups
-- where the watch is refused.
local watched = false
if fs and fs.watch then
    watched = fs.watch(ANIM_DIR, function() refresh() end) ~= nil
end
if not watched then timer.every(5000, refresh) end
-- Theme swaps do not change the listing, so the glyph colour is the one
-- thing here that needs a repaint of its own.
theme.subscribe(function() host.redraw() end)

return {
    measure = function(max_w, max_h)
        return SLOT, max_h
    end,

    draw = function(wd, h)
        sd.begin(wd, h)
        sd.rect(0, 0, wd, h, 0x00000000, 4)
        sd.hit(1)
        local size = math.min(GLYPH_SIZE, h - 4)
        if size < 4 then
            -- Degenerate height: nothing readable to draw.
            sd.finish()
            return
        end
        -- Follow the bar like the network widget does: the icons and
        -- readings carry the theme accent, so the glyph takes it too
        -- and repaints on a theme swap via the subscription below.
        local ok, t = pcall(theme.get)
        local col = ok and t.colors and (t.colors.accent or t.colors.foreground) or nil
        -- Measured on this machine: the star's ink centre lands five
        -- eighths of an em below the sd.text origin and the ink is half
        -- an em tall, so aim the centre one pixel above the band
        -- middle, where the neighbouring icons sit. Both offsets scale
        -- with the size, so the glyph stays centred at every bar
        -- height.
        local y = math.floor(h / 2) - math.floor(size * 5 / 8) - 1
        sd.text(math.floor((wd - INK_W) / 2), y, GLYPH, size, col)
        sd.finish()
    end,

    tooltip = function()
        return { { text = "Niri animation: " .. (active or "?") } }
    end,

    menu = function()
        local items = {}
        for _, name in ipairs(presets) do
            items[#items + 1] = {
                kind = "item",
                id = "pick:" .. name,
                label = pretty(name),
                checked = (name == active) and "1" or "0",
                enabled = "1",
            }
        end
        if #items == 0 then
            items[1] = { kind = "item", id = "", label = "No animation presets found", enabled = "0" }
        end
        return items
    end,

    menu_activate = function(id)
        local name = type(id) == "string" and id:match("^pick:(.+)$")
        if name then
            -- The set script links the preset and fires the OSD; refresh
            -- right after so the check moves even if the menu closed.
            process.spawn({ SET_SCRIPT, name }, function() refresh() end)
        end
        return { close = "1" }
    end,
}