-- niri-anim-widget: one sparkles glyph in the bar for the niri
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
local log = require("otter.log")

local ANIM_DIR = "/home/cannonball/.config/niri/animations"
local SET_SCRIPT = "/home/cannonball/.local/bin/niri-anim-set.sh"
local GLYPH = "\226\156\168"     -- sparkles
local FONT_SIZE = 12             -- a little taller than the chip digits
local SLOT = 16                  -- fixed icon slot; text width of the
                                 -- emoji-range glyph over-reports its
                                 -- advance and left dead air on the right
local INK = 13                   -- the glyph's ink width at FONT_SIZE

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
timer.every(5000, refresh)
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
        local size = math.min(FONT_SIZE, h - 4)
        local ok, t = pcall(theme.get)
        local col = ok and t.colors and t.colors.accent or nil
        -- Centre the ink, not the reported advance: the sparkles glyph is
        -- thinner than its slot, so centre the measured ink width.
        sd.text(math.floor((wd - INK) / 2), math.floor((h - size) / 2) - 1,
            GLYPH, size, col)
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