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
local log = require("otter.log")

-- Bar config for the three native views, re-read on bar reload.
local cc = bar.config("cpu_load")
local ct = bar.config("cpu_temp")
local cm = bar.config("memory")

-- Every sysinfo read is guarded: a raise there (a /proc read failing under
-- heavy load, a watchdog timeout on a busy delivery batch) would unload the
-- whole widget, and the host keeps a failed plugin gone until Reload. Under
-- load the read fails, the caller keeps the last known value, and the widget
-- survives. The same applies to the tooltip and menu payloads.

local function read_cpu()
  local ok, v = pcall(si.cpu)
  if ok and type(v) == "number" then return math.floor(v + 0.5) end
  return nil
end

local function read_temp()
  local ok, t = pcall(si.temperature)
  if ok and t then return math.floor(t + 0.5) end
  return nil
end

local function read_mem()
  local ok, m = pcall(si.memory)
  if ok and type(m) == "table" and type(m.percent) == "number" then
    return math.floor(m.percent + 0.5)
  end
  return nil
end

local cpu_pct = read_cpu() or 0
local celsius = read_temp()
local mem_pct = read_mem() or 0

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
local LEAD = 1                     -- px pad before the watts icon
local GAP = 2                      -- px between icon and value
local TRAIL = 2                    -- px trailing pad after the watts value
local TRIM = 4                     -- px of each native view's own side pad
                                   -- that the neighbour may overlap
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
  return string.format("%.0f W", watts)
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
-- A failed read leaves the previous value on screen instead of raising.
-- The whole body is guarded so no transient failure can unload the widget.
timer.every(3000, function()
  local ok = pcall(function()
    local changed = false
    local p = read_cpu()
    if p and p ~= cpu_pct then cpu_pct = p; changed = true end
    local n = read_temp()
    if n and n ~= celsius then celsius = n; changed = true end
    local m = read_mem()
    if m and m ~= mem_pct then mem_pct = m; changed = true end
    if changed then host.redraw() end
    sample_power()
  end)
  if not ok then
    log.warn("system-monitor-combo: poll failed, keeping last values")
  end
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

-- Each group reserves room for its widest reading (three digits for the
-- percentages and the watts), so a digit coming or going never changes
-- the widget width and never pushes the other widgets around. The
-- reserved slack is spread evenly over the gaps between the groups, so
-- the values always sit at an even distance: tight but never touching.
local GROUP = 6                  -- px between groups before slack spread
local DW = text_w("0", FONT_SIZE) -- one digit's advance
local nat = { cpu = {}, temp = {}, mem = {} } -- last used width per digit count

local function dnum(s)
  local d = #(tostring(s):match("%d+") or "0")
  if d < 1 then d = 1 end
  if d > 3 then d = 3 end
  return d
end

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
  local t = theme.get()
  local pcolor = watts and t.colors.accent or t.colors.muted
  local iname = resolve_icon()
  local psize = math.min(FONT_SIZE, h)
  local pisize = math.min(ICON_SIZE, h - 6)
  local piy = math.floor((h - pisize) / 2) - 1
  local ptxt = power_label()
  local pu = LEAD + (iname and (pisize + GAP) or 0)
             + text_w(ptxt, psize) + TRAIL
  local d1 = dnum(cpu_pct)
  local d2 = dnum(celsius or 0)
  local d3 = dnum(ptxt)
  local d4 = dnum(mem_pct)

  -- Gap spread: the reserved three-digit slack that the current
  -- readings do not need is divided evenly over the three gaps, so
  -- the distance between groups stays even. Uses the previous frame's
  -- used widths; the first frames simply draw tight.
  local c1 = nat.cpu[d1]
  local c2 = nat.temp[d2]
  local c4 = nat.mem[d4]
  local e = 0
  if c1 and c2 and c4 then
    local packed = c1 - 13 + c2 - 7 + c4 + pu - 8 + 3 * GROUP
    e = math.max(0, math.floor((width - packed) / 3))
  end
  local g = GROUP + e

  -- Every group is lifted one pixel together. The memory view's small %
  -- unit hangs below the digit baseline and loses its last row to the
  -- bar edge at y=0; lifting just the memory group would misalign it,
  -- so all four groups share the lift and stay on one baseline.
  local LIFT = -1
  local x = 0
  local u = w.draw("cpu_load", x, LIFT, h, view_cpu, nil) - TRIM
  nat.cpu[d1] = u
  x = x + u + g - 13
  local x2 = x
  u = w.draw("cpu_temp", x, LIFT, h, view_temp, nil) - TRIM
  nat.temp[d2] = u
  x = x + u + g - 7
  -- Power group, drawn by hand: icon + watts in the theme colours,
  -- sitting between the temperature and memory groups.
  x = x + LEAD
  local xp = x
  if iname then
    sd.icon(x, piy, iname, pisize, pcolor)
    x = x + pisize + GAP
  end
  -- Same height-relative centring as the other widgets: slot centre plus
  -- the ink offset for this size, so it stays on one baseline at any bar
  -- height.
  sd.text(x, math.floor(h / 2) + math.floor(psize / 3) - psize - 1, ptxt, psize, pcolor)
  x = x + text_w(ptxt, psize) + TRAIL + g
  -- The memory view carries the largest leading pad of the natives, so
  -- the group is drawn 10px closer, on top of the shared TRIM. One pixel
  -- up as well: the view's small % unit sits on the very bottom of the
  -- slot and loses its last row to the bar edge otherwise.
  x = x - 8
  -- The view clips the small % unit one column short when it lays itself
  -- out at its natural width, so it is handed a 52px slot instead: wide
  -- enough for the glyph, no wider than the gap it already reserves.
  u = w.draw("memory", x, LIFT, h, view_mem, 52) - TRIM
  nat.mem[d4] = u
  sd.finish()

  -- Reserved total for the current digit counts. The allocation only
  -- ever grows, when a wider reading appears, so other widgets never
  -- get pushed around by a digit coming or going.
  local res = u + (3 - d4) * DW
  res = res + (nat.cpu[d1] or u) + (3 - d1) * DW
  res = res + (nat.temp[d2] or u) + (3 - d2) * DW
  res = res + pu + (3 - d3) * DW
  if res > width then
    width = res
    host.redraw()
  end
end

local gib = 1024 * 1024 * 1024

-- The value block shown on hover and in the click popup, one string per
-- line: usage, load averages, temperature, power, RAM, and swap when the
-- kernel reports one.
local function info_lines()
  -- Same guard discipline as the poll: a raise in a read the host performs
  -- on hover or menu open would unload the widget.
  local okl, one, five, fifteen = pcall(si.load)
  if not okl then one, five, fifteen = nil, nil, nil end
  local okm, m = pcall(si.memory)
  if not okm or type(m) ~= "table" then m = nil end
  if not m then m = { used = 0, total = 0, percent = 0 } end
  local okt, t = pcall(si.temperature)
  if not okt then t = nil end
  local lines = {
    string.format("CPU usage: %d%%", cpu_pct),
    (one and five and fifteen)
      and string.format("Load averages: %.2f, %.2f, %.2f", one, five, fifteen)
      or "Load averages: N/A",
    t and string.format("Temperature: %dC", math.floor(t + 0.5))
      or "Temperature: N/A",
    watts and string.format("Power: %.2f W (avg over 3.0s)", watts)
      or "Power: unavailable (no RAPL package counter)",
    string.format("RAM: %.1f/%.1f GiB (%d%%)",
                  m.used / gib, m.total / gib, m.percent),
  }
  local swap_total = m.swap_total or 0
  if swap_total > 0 then
    lines[#lines + 1] = string.format("Swap: %.1f/%.1f GiB (%d%%)",
                                      (m.swap_used or 0) / gib,
                                      swap_total / gib,
                                      m.swap_percent or 0)
  end
  return lines
end

return {
  measure = function(max_w, max_h)
    if width > 0 then return width, max_h end
    return max_h * 12, max_h      -- four groups' worth of first-frame guess
  end,

  draw = draw_combo,

  -- The host shows one tooltip record, so all values go into a single
  -- text block built by info_lines.
  tooltip = function()
    return { { text = table.concat(info_lines(), "\n") } }
  end,

  -- The click popup lists the same values as the hover tooltip, one row
  -- per line, read-only like the native cpu_temp sensor list.
  menu = function()
    local items = {}
    for _, line in ipairs(info_lines()) do
      items[#items + 1] = { kind = "item", id = "", label = line, enabled = "0" }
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