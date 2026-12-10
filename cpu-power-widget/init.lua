-- cpu-power-widget: live CPU package power draw for otter-bar.
--
-- Reads the kernel's RAPL energy counter (powercap sysfs), keeps the
-- previous sample in widget state, and shows the average draw over the
-- sampling window in watts. No wattage API exists in the plugin host,
-- so the probe is a small shell command (needs the "spawn" capability)
-- that cats the counter; all maths happen here in Lua.
--
-- Works on any machine exposing /sys/class/powercap/*/energy_uj for a
-- "package-0" domain (Intel RAPL, and AMD via the amd_energy/rapl
-- modules). Otherwise the widget shows "n/a".

local host = require("otter.host")
local theme = require("otter.theme")
local process = require("otter.process")
local timer = require("otter.timer")
local widgets = require("otter.ui.widgets")

-- Small on-disk cache of the last reading. A theme change reloads this
-- module and wipes widget state; without the cache the widget flashes grey
-- "n/a" until the next probe lands, while native widgets repaint instantly.
-- Restoring the cached value makes the repaint immediate and correctly
-- themed. Needs the fs-write root in plugin.toml; if the host withholds the
-- capability the require fails and the widget just runs uncached.
local ok_fs, fs = pcall(require, "otter.fs")
local CACHE_PATH = "~/.local/share/otter-shell/cpu-power-cache"
local CACHE_MAX_AGE_MS = 10000   -- older readings are stale, show n/a

local function cache_write(w, ms)
  if not ok_fs then return end
  pcall(fs.write, CACHE_PATH, w and string.format("%.4f %d", w, ms) or "")
end

local function cache_read()
  if not ok_fs then return nil end
  local ok, content = pcall(fs.read, CACHE_PATH)
  if not ok or type(content) ~= "string" then return nil end
  local ws, ms = content:match("^([%d%.]+)%s+(%d+)$")
  local w, stamp = tonumber(ws), tonumber(ms)
  if w and stamp and timer.now_ms() - stamp < CACHE_MAX_AGE_MS then
    return w
  end
  return nil
end

-- ---- configuration ----------------------------------------------------

-- Sampling window in milliseconds. Longer = smoother, less jittery watts.
local SAMPLE_MS = 2000

-- Delay for the one-shot probe that seeds the first reading after a load.
-- A theme change reloads this module, and waiting a full SAMPLE_MS window
-- would leave it grey "n/a" for seconds while native widgets repaint at
-- once; the seed fills icon and value within SEED_MS instead.
local SEED_MS = 300

-- Optional upper bound for colour scaling, e.g. the CPU's TDP in watts.
-- nil = keep the neutral icon colour at any draw.
local MAX_WATTS = nil -- e.g. 105 for a Ryzen 9 5950X

-- Drawing style matches the bar's other system-monitor widgets:
-- a coloured icon glyph, a small gap, then the value in the same colour.
-- Every colour is a theme role (see otter-theme tokens), so the widget
-- follows the selected palette/preset; nothing is hard-coded.
-- Icon candidates, tried in order; the first one the icon theme resolves
-- wins. The xsi-* names live in hicolor, the base theme every theme
-- inherits, so they resolve even when a coloured theme lacks the glyph.
-- An unresolvable name would make sd.icon raise and the host unload the
-- plugin, so the draw guards with widgets.icon_exists like active_window.
-- Note: the bar's icon rasteriser only searches XDG_DATA_DIRS (system
-- paths), so user-installed icons under ~/.local/share never render;
-- stick to system theme names here.
local ICON_CANDIDATES = {
  "xsi-physics-watts-symbolic",    -- watts symbol (hicolor base), primary
  "xsi-thunderbolt-symbolic",      -- lightning bolt glyph (hicolor base)
  "xsi-cpu-symbolic",              -- CPU chip glyph (hicolor base)
  -- xsi-power-symbolic is deliberately absent: its true shape is a
  -- lightning bolt, but the bar's icon rasteriser mangles that SVG into
  -- a star-shaped artefact, so it is not safe as a candidate here.
}
local icon_name = nil               -- resolved lazily, cached
local icon_resolved = false
local function resolve_icon()
  if icon_resolved then return icon_name end
  icon_resolved = true
  for _, name in ipairs(ICON_CANDIDATES) do
    local ok, exists = pcall(widgets.icon_exists, name)
    if ok and exists then
      icon_name = name
      break
    end
  end
  return icon_name                  -- nil = draw text only, never raise
end
-- Width of `s` at font size `size`. Prefers the bar's own measurer; if its
-- signature does not cooperate, falls back to a generous per-char estimate.
local function text_w(s, size)
  local ok, v = pcall(widgets.text_width, s, size)
  if ok and type(v) == "number" and v > 0 then return v end
  return #s * size * 0.72 + 4
end
local GAP = 6                        -- px between icon and value
-- 14, not the bar's nominal 16: the chip glyph fills its whole box, so a
-- 16px draw reads bigger than the native widgets' ~14px glyphs.
local ICON_SIZE = 14

-- Probe: print the RAPL package energy counter in microjoules.
local PROBE = {
  "sh", "-c",
  [[for d in /sys/class/powercap/*; do
       if [ "$(cat "$d/name" 2>/dev/null)" = "package-0" ]; then
         cat "$d/energy_uj"
         exit 0
       fi
     done
     exit 1]],
}

-- ---- state ------------------------------------------------------------

local prev_uj = nil      -- previous energy sample, microjoules
local prev_ms = nil      -- when it was taken, ms
local watts = nil        -- last computed average draw
local running = false    -- guard against overlapping probes

local FONT_SIZE = 13
-- The bar already spaces widget slots, so a symmetric pad here stacks on
-- top of it and opens a visible gap after the value. Keep a small left
-- inset for the icon and no right pad at all.
local PAD_LEFT = 4
local PAD_RIGHT = 0

local function label()
  if not watts then return "n/a" end
  if watts >= 100 then return string.format("%.0f W", watts) end
  return string.format("%.1f W", watts)
end

-- ---- sampling ---------------------------------------------------------

local function sample()
  if running then return end
  running = true
  process.spawn(PROBE, function(code, out)
    running = false
    if code ~= 0 then
      -- no RAPL on this machine (or no permission): show n/a
      if watts ~= nil then watts = nil end
      prev_uj, prev_ms = nil, nil
      cache_write(nil)
      host.redraw()
      return
    end

    local uj = tonumber((out or ""):match("(%d+)"))
    local now = timer.now_ms()
    if uj == nil then return end

    if prev_uj and prev_ms and now > prev_ms then
      local delta_uj = uj - prev_uj
      if delta_uj >= 0 then
        -- counter did not wrap; average draw over the window
        local seconds = (now - prev_ms) / 1000
        local w = (delta_uj / 1e6) / seconds
        if w ~= watts then
          watts = w
          cache_write(w, now)
          host.redraw()       -- only a changed reading costs a frame
        end
      else
        -- energy_uj wrapped around; skip this interval
        watts = nil
        cache_write(nil)
        host.redraw()
      end
    end
    prev_uj, prev_ms = uj, now
  end)
end

-- Colours follow the theme: redraw when it changes.
theme.subscribe(function() host.redraw() end)

watts = cache_read()             -- repaint a reload with the last reading
sample()
timer.after(SEED_MS, sample)     -- first reading soon after a (re)load
timer.every(SAMPLE_MS, sample)

-- ---- drawing ----------------------------------------------------------

-- Icon and value text carry the same status colour from the theme's
-- semantic roles, like the bar's other monitor widgets.
local function icon_color(t)
  if not watts then return t.colors.muted end     -- disabled content role
  if MAX_WATTS then
    local frac = math.min(1, watts / MAX_WATTS)
    if frac >= 0.85 then return t.colors.danger end   -- near the ceiling
    if frac >= 0.6 then return t.colors.warning end
  end
  return t.colors.accent                          -- normal draw
end

return {
  measure = function(max_w, max_h)
    local size = math.min(FONT_SIZE, max_h)
    local tw = text_w(label(), size)
    local icon_w = resolve_icon() and (ICON_SIZE + GAP) or 0
    return math.min(math.ceil(PAD_LEFT + icon_w + tw + PAD_RIGHT), max_w), max_h
  end,

  draw = function(w, h)
    local t = theme.get()
    local icolor = icon_color(t)
    -- Bar convention (cpu_load, cpu_temp, battery): the value text shares the
    -- widget's semantic status colour with its icon, so glyph and value move
    -- together with the palette/preset instead of sitting in plain foreground.
    local tcolor = icolor
    local size = math.min(FONT_SIZE, h)
    local isize = math.min(ICON_SIZE, h - 6)
    local iy = math.floor((h - isize) / 2)
    local iname = resolve_icon()
    local tx = PAD_LEFT
    local txt = label()

    sd.begin(w, h)
    -- Invisible full-widget plate, like the cmd-watch example: sd.hit tags
    -- the node before it, so this makes the whole widget (icon included) the
    -- click target instead of only the value text. Alpha 00 draws nothing.
    sd.rect(0, 0, w, h, 0x00000000, 4)
    sd.hit(1)
    if iname then
      sd.icon(tx, iy, iname, isize, icolor)
      tx = tx + isize + GAP
    end
    -- A node wider than the frame makes the host refuse the whole frame, so
    -- shrink the value until it fits and drop it rather than overflow.
    while size > 9 and tx + text_w(txt, size) > w do size = size - 1 end
    if tx + text_w(txt, size) <= w then
      sd.text(tx, math.floor(h / 2) + math.floor(size / 3) - size, txt, size, tcolor)
    end
    sd.finish()
  end,

  event = function(kind, id)
    if kind == "click" and id == 1 then
      -- force a fresh sample immediately
      sample()
    end
  end,

  tooltip = function()
    if not watts then
      return { { text = "CPU power: unavailable (no RAPL package counter)" } }
    end
    return { { text = string.format("CPU package draw: %.2f W (avg over %.1fs)",
                                    watts, SAMPLE_MS / 1000) } }
  end,
}