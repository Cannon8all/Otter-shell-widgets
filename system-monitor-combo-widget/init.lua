-- System-Monitor-Combo-Widget: CPU usage, CPU temperature and memory
-- usage packed into one bar slot. Draws the three native widget views
-- (otter.ui.widgets) back to back in a single frame, so icons, colours
-- and thresholds stay exactly as configured for cpu_load, cpu_temp and
-- memory. All data is read in-process from otter.desktop.sysinfo; no
-- spawned processes, no disk writes.

local w = require("otter.ui.widgets")
local host = require("otter.host")
local bar = require("otter.bar")
local timer = require("otter.timer")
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

-- Poll at the native widgets' cadence; redraw only when a value changes.
timer.every(3000, function()
  local p, n, m = read_cpu(), read_temp(), read_mem()
  local changed = false
  if p ~= cpu_pct then cpu_pct = p; changed = true end
  if n ~= celsius then celsius = n; changed = true end
  if m ~= mem_pct then mem_pct = m; changed = true end
  if changed then host.redraw() end
end)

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
  view_cpu.percent = cpu_pct
  view_temp.celsius = celsius
  view_mem.percent = mem_pct
  local x = 0
  x = x + w.draw("cpu_load", x, 0, h, view_cpu, nil)
  x = x + w.draw("cpu_temp", x, 0, h, view_temp, nil)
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
    return max_h * 9, max_h
  end,

  draw = draw_combo,

  tooltip = function()
    local one, five, fifteen = si.load()
    local t = si.temperature()
    local m = si.memory()
    local lines = {
      { text = string.format("CPU Usage: %d%%\nLoad: %.2f, %.2f, %.2f",
                             cpu_pct, one, five, fifteen) },
      { text = t and string.format("Temperature: %dC", math.floor(t + 0.5))
                   or "Temperature: N/A" },
      { text = string.format("Memory: %.1f/%.1f GiB (%d%%)",
                             m.used / gib, m.total / gib, m.percent) },
    }
    if m.swap_total > 0 then
      lines[#lines + 1] = { text = string.format("Swap: %.1f/%.1f GiB (%d%%)",
                                                 m.swap_used / gib,
                                                 m.swap_total / gib,
                                                 m.swap_percent) }
    end
    return lines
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
}