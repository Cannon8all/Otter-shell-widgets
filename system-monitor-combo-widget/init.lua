-- System-Monitor-Combo-Widget: CPU usage, CPU temperature, CPU power
-- draw and memory usage packed into one bar slot, in that order. The first three are drawn
-- as the native widget views (otter.ui.widgets) back to back in a single
-- frame, so icons, colours and thresholds stay exactly as configured for
-- cpu_load, cpu_temp and memory. Usage, temperature and memory are read
-- in-process from otter.desktop.sysinfo; the power group reads the kernel
-- RAPL energy counter (the widget's only spawned process) and shows n/a
-- when no counter is readable. The last reading is cached to one scoped
-- file so a bar reload repaints it at once instead of showing n/a.

local w = require("otter.ui.widgets")
local host = require("otter.host")
local bar = require("otter.bar")
local timer = require("otter.timer")
local theme = require("otter.theme")
local process = require("otter.process")
local si = require("otter.desktop.sysinfo")

-- Bar config for the three native views, re-read on bar reload.
local cc = bar.config("cpu_load")
local ct = bar.config("cpu_temp")
local cm = bar.config("memory")

local function read_cpu() return math.floor(si.cpu() + 0.5) end
local function read_temp() local t = si.temperature(); return t and math.floor(t + 0.5) end
local function read_mem() return math.floor(si.memory().percent + 0.5) end

local cpu_pct = read_cpu()
local celsius = read_temp()
local mem_pct = read_mem()

-- ---- CPU power (RAPL) --------------------------------------------------
-- Same counter and probe as cpu-power-widget: average package draw over
-- the sampling window, n/a when no counter is readable.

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

-- Icon names tried in order; the first one the icon theme resolves wins.
local ICON_CANDIDATES = {
  "xsi-power-symbolic",            -- power glyph (hicolor base), primary
  "xsi-physics-watts-symbolic",    -- watts symbol (hicolor base)
  "xsi-thunderbolt-symbolic",      -- lightning bolt glyph (hicolor base)
  "xsi-cpu-symbolic",              -- CPU chip glyph (hicolor base)
}
local icon_name, icon_resolved = nil, false
local function resolve_icon()
  if icon_resolved then return icon_name end
  icon_resolved = true
  for _, name in ipairs(ICON_CANDIDATES) do
    local ok, exists = pcall(w.icon_exists, name)
    if ok and exists then
      icon_name = name
      break
    end
  end
  return icon_name                 -- nil = draw text only, never raise
end
-- Width of `s` at font size `size`.
local function text_w(s, size)
  local ok, v = pcall(w.text_width, s, size)
  if ok and type(v) == "number" and v > 0 then return v end
  return #s * size * 0.72 + 4
end
local LEAD = 3                     -- px pad before the icon, matching the
local GAP = 2                      -- px between icon and value
local TRAIL = 6                    -- px trailing pad after the watts value
local ICON_SIZE = 14
local FONT_SIZE = 13

local prev_uj, prev_ms = nil, nil  -- previous energy sample and its time
local watts = nil                  -- last computed average draw
local probing = false              -- guard against overlapping probes

-- Reload cache: same file as cpu-power-widget, so the two share one cache
-- and the grant is scoped to that single path. Holds the last reading and
-- its timestamp only; readings older than the window count as stale.
local ok_fs, fs = pcall(require, "otter.fs")
local CACHE_PATH = "~/.local/share/otter-shell/cpu-power-cache"
local CACHE_MAX_AGE_MS = 10000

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

local function power_label()
  if not watts then return "n/a" end
  if watts >= 100 then return string.format("%.0f W", watts) end
  return string.format("%.1f W", watts)
end

local function sample_power()
  if probing then return end
  probing = true
  process.spawn(PROBE, function(code, out)
    probing = false
    if code ~= 0 then
      -- no RAPL on this machine (or no permission): show n/a
      if watts ~= nil then watts = nil; host.redraw() end
      prev_uj, prev_ms = nil, nil
      cache_write(nil)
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
        local wd = (delta_uj / 1e6) / seconds
        if wd ~= watts then
          watts = wd
          cache_write(wd, now)
          host.redraw()
        end
      else
        watts = nil                -- counter wrapped; skip this interval
        cache_write(nil)
        host.redraw()
      end
    end
    prev_uj, prev_ms = uj, now
  end)
end

watts = cache_read()               -- repaint a reload with the last reading
sample_power()
timer.after(300, sample_power)     -- first reading soon after a (re)load

-- Poll at the native widgets' cadence; redraw only when a value changes.
timer.every(3000, function()
  local p, n, m = read_cpu(), read_temp(), read_mem()
  local changed = false
  if p ~= cpu_pct then cpu_pct = p; changed = true end
  if n ~= celsius then celsius = n; changed = true end
  if m ~= mem_pct then mem_pct = m; changed = true end
  if changed then host.redraw() end
  sample_power()
end)

-- The power group is coloured from the theme: repaint when it changes.
theme.subscribe(function() host.redraw() end)

-- One view table per native widget, refilled each draw.
local view_cpu = {
  color = cc.color, warning_color = cc.warning_color, critical_color = cc.critical_color,
  background = cc.background_color, warning_threshold = cc.warning_threshold,
  critical_threshold = cc.critical_threshold,
}
local view_temp = {
  color = ct.color, warning_color = ct.warning_color, critical_color = ct.critical_color,
  background = ct.background_color, warning_threshold = ct.warning_temp,
  critical_threshold = ct.critical_temp,
}
local view_mem = {
  color = cm.color, warning_color = cm.warning_color, critical_color = cm.critical_color,
  background = cm.background_color, warning_threshold = cm.warning_threshold,
  critical_threshold = cm.critical_threshold,
}

-- Width is known only after a draw: first measure guesses (three native
-- widgets wide), first draw reports the real width and asks for a relayout.
local width = 0

local function draw_combo(wd, h)
  sd.begin(wd, h)
  -- Invisible full-widget plate, then the hit tag on it: makes the whole
  -- widget the click target so pointer events reach event.
  sd.rect(0, 0, wd, h, 0x00000000, 4)
  sd.hit(1)
  view_cpu.percent = cpu_pct
  view_temp.celsius = celsius
  view_mem.percent = mem_pct
  local x = 0
  x = x + w.draw("cpu_load", x, 0, h, view_cpu, nil)
  x = x + w.draw("cpu_temp", x, 0, h, view_temp, nil)
  -- Power group, drawn by hand: icon + watts in the theme colours,
  -- sitting between the temperature and memory groups.
  local t = theme.get()
  local pcolor = watts and t.colors.accent or t.colors.muted
  local iname = resolve_icon()
  local psize = math.min(FONT_SIZE, h)
  local pisize = math.min(ICON_SIZE, h - 6)
  local piy = math.floor((h - pisize) / 2)
  local ptxt = power_label()
  -- Side pads: the native views carry their own leading/trailing space,
  -- so the hand-drawn group adds the same amount on both sides.
  x = x + LEAD
  if iname then
    sd.icon(x, piy, iname, pisize, pcolor)
    x = x + pisize + GAP
  end
  sd.text(x, math.floor(h / 2) + math.floor(psize / 3) - psize, ptxt, psize, pcolor)
  -- Trailing pad: without it the watts value sits flush against the
  -- memory icon, much tighter than the native groups' own spacing.
  x = x + text_w(ptxt, psize) + TRAIL
  x = x + w.draw("memory", x, 0, h, view_mem, nil)
  sd.finish()
  if x ~= width then
    width = x
    host.redraw()
  end
end

local gib = 1024 * 1024 * 1024

return {
  measure = function(max_w, max_h)
    if width > 0 then return width, max_h end
    return max_h * 12, max_h      -- four groups' worth of first-frame guess
  end,

  draw = draw_combo,

  -- The host shows one tooltip record, so all values go into a single
  -- text block, one value per line: usage, load, temperature, power, RAM.
  tooltip = function()
    local one, five, fifteen = si.load()
    local t = si.temperature()
    local m = si.memory()
    local lines = {
      string.format("CPU usage: %d%%", cpu_pct),
      string.format("Load averages: %.2f, %.2f, %.2f", one, five, fifteen),
      t and string.format("Temperature: %dC", math.floor(t + 0.5))
        or "Temperature: N/A",
      watts and string.format("Power: %.2f W (avg over 3.0s)", watts)
        or "Power: unavailable (no RAPL package counter)",
      string.format("RAM: %.1f/%.1f GiB (%d%%)",
                    m.used / gib, m.total / gib, m.percent),
    }
    if m.swap_total > 0 then
      lines[#lines + 1] = string.format("Swap: %.1f/%.1f GiB (%d%%)",
                                        m.swap_used / gib,
                                        m.swap_total / gib,
                                        m.swap_percent)
    end
    return { { text = table.concat(lines, "\n") } }
  end,

  -- Same sensor list as the native cpu_temp click menu.
  menu = function()
    local kinds = { coretemp = "CPU", k10temp = "CPU", gpu = "GPU" }
    local items = {}
    for _, s in ipairs(si.sensors()) do
      local line = (kinds[s.type] or s.name or "") ..
                   (s.celsius and string.format("  %dC", s.celsius) or "  N/A")
      items[#items + 1] = { kind = "item", id = "", label = line, enabled = "0" }
    end
    if #items == 0 then
      items[1] = { kind = "item", id = "", label = "No temperature sensors", enabled = "0" }
    end
    return items
  end,

  -- A left click on a widget that exports menu opens the menu and sends
  -- no click event, so the fresh-sample shortcut (as in the standalone
  -- cpu-power-widget) lives on middle click instead.
  event = function(kind, id)
    if kind == "middle_click" and id == 1 then sample_power() end
  end,
}