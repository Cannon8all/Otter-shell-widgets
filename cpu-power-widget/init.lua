-- cpu-power-widget: live CPU package power draw for otter-bar.
-- Reads the kernel's RAPL energy counter and shows the average draw
-- over the sampling window in watts; "n/a" when unavailable.

local host = require("otter.host")
local theme = require("otter.theme")
local process = require("otter.process")
local timer = require("otter.timer")
local widgets = require("otter.ui.widgets")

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
local SAMPLE_MS = 3000   -- matches the native cpu_load/cpu_temp/memory widgets

-- Delay before the first reading after a (re)load.
local SEED_MS = 300

-- Optional upper bound for colour scaling, e.g. the CPU's TDP in watts.
-- nil = keep the neutral icon colour at any draw.
local MAX_WATTS = nil -- e.g. 105 for a Ryzen 9 5950X

-- Icon names tried in order; the first one the icon theme resolves wins.
local ICON_CANDIDATES = {
  "xsi-power-symbolic",            -- power glyph (hicolor base), primary
  "xsi-physics-watts-symbolic",    -- watts symbol (hicolor base)
  "xsi-thunderbolt-symbolic",      -- lightning bolt glyph (hicolor base)
  "xsi-cpu-symbolic",              -- CPU chip glyph (hicolor base)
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
-- Width of `s` at font size `size`.
local function text_w(s, size)
  local ok, v = pcall(widgets.text_width, s, size)
  if ok and type(v) == "number" and v > 0 then return v end
  return #s * size * 0.72 + 4
end
local GAP = 6                        -- px between icon and value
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
local PAD_LEFT = 1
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
          host.redraw()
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
    local tcolor = icolor
    local size = math.min(FONT_SIZE, h)
    local isize = math.min(ICON_SIZE, h - 6)
    local iy = math.floor((h - isize) / 2)
    local iname = resolve_icon()
    local tx = PAD_LEFT
    local txt = label()

    sd.begin(w, h)
    -- Invisible full-widget plate: makes the whole widget the click target.
    sd.rect(0, 0, w, h, 0x00000000, 4)
    sd.hit(1)
    if iname then
      sd.icon(tx, iy, iname, isize, icolor)
      tx = tx + isize + GAP
    end
    -- Shrink the value until it fits the frame, then drop it rather than overflow.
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