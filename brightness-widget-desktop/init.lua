-- Brightness widget for machines without a panel backlight: desktops driving
-- external monitors. The stock brightness widget reads and adjusts the sysfs
-- backlight and hides itself when there is none; this one falls back to DDC/CI
-- so external-monitor brightness is still readable and scroll-adjustable.
--
-- Source choice: the backlight when one exists (br.get() non-nil), otherwise
-- the selected display from br.ddc_displays(), adjusted with
-- br.adjust_ddc(index, delta) on a 1-based index. Scroll steps 5% per tick
-- with the same 50 ms debounce as the native widget. On DDC-only machines a
-- left click cycles the selected display, since some monitors ignore writes
-- and the user needs a way to point the widget at one that responds. The hover
-- text names the level and where it comes from; a left click opens the bar's
-- brightness slider when a backlight exists.
local w = require("otter.ui.widgets")
local theme = require("otter.theme")
local host = require("otter.host")
local br = require("otter.desktop.brightness")
local timer = require("otter.timer")

local bar = require("otter.bar")
-- Same theme hooks as the stock brightness widget.
local conf = bar.config("brightness")
local t = theme.get()
theme.subscribe(function() t = theme.get(); host.redraw() end)

local STEP = 5
local DEBOUNCE_MS = 50

-- The native widget's padding is the theme's tiny spacing.
local function metrics(h) return w.metrics(h, t.spacing.tiny) end

-- DDC display entries are a native table. Verified shape on otter-shell
-- 0.13.79 with ddcutil 2.2.7: bus, index and name, with no level field, so
-- the number below is a best effort for hosts that do expose one.
local function ddc_level(d)
  if type(d) ~= "table" then return nil end
  for _, k in ipairs({ "brightness", "percent", "value", "level" }) do
    if type(d[k]) == "number" then return d[k] end
  end
  return nil
end

-- Entries carry names like "ACR:XB271HU:#serial"; "ACR XB271HU" reads better
-- in a tooltip than the raw colon form.
local function ddc_label(d, i)
  if type(d) == "table" then
    local name = d.connector or d.name or d.output
    if name then
      name = tostring(name)
      local mfg, model = name:match("^([^:]+):([^:]+)")
      if model then return mfg .. " " .. model end
      return name
    end
  end
  return "display " .. i
end

-- Selected DDC display, 1-based. Left clicks cycle it on DDC-only machines.
local target = 1

-- The active source: "backlight", "ddc" (index into ddc_displays) or nil.
local function source()
  if br.get() ~= nil then return "backlight" end
  local ok, displays = pcall(br.ddc_displays)
  if ok and type(displays) == "table" and #displays > 0 then
    return "ddc", math.min(math.max(target, 1), #displays)
  end
  return nil
end

-- Current level, or nil when the source cannot report one.
local function level_of(src, idx)
  if src == "backlight" then return br.get() end
  local ok, displays = pcall(br.ddc_displays)
  if ok and type(displays) == "table" and displays[idx] then
    return ddc_level(displays[idx])
  end
  return nil
end

local cooling = false

local wd = {
  measure = function(max_w, max_h)
    if not source() then return 0, max_h end
    local m = metrics(max_h)
    return m.icon_size + m.edge_padding * 2, max_h
  end,

  draw = function(wd_, h)
    local m = metrics(h)
    sd.begin(wd_, h)
    sd.rect(0, 0, wd_, h, conf.background_color, 0)
    sd.icon(m.edge_padding, w.icon_y(0, h, m.icon_size), "brightness",
            m.icon_size, conf.color)
    sd.hit(1)
    sd.finish()
  end,

  -- Scroll within the debounce window is dropped, as the native widget drops
  -- its rapid repeats. A click cycles the DDC target so the user can point the
  -- widget at a monitor that actually answers writes; the bar only forwards
  -- clicks when the widget offers no menu, which is the DDC-only case.
  event = function(kind)
    if kind == "click" then
      local src = source()
      if src == "ddc" then
        local okd, displays = pcall(br.ddc_displays)
        local n = (okd and type(displays) == "table") and #displays or 0
        if n > 1 then
          target = (target % n) + 1
          host.redraw()
        end
      end
      return
    end
    local d = kind == "scroll_down" and STEP
              or (kind == "scroll_up" and -STEP or nil)
    if not d or cooling then return end
    local src, idx = source()
    if not src then return end
    cooling = true
    timer.after(DEBOUNCE_MS, function() cooling = false end)
    local ok
    if src == "backlight" then
      ok = br.adjust(d) ~= nil
    else
      ok = br.adjust_ddc(idx, d)
    end
    if ok then host.redraw() end
  end,

  tooltip = function()
    local src, idx = source()
    if not src then
      return { { text = "Brightness: unavailable\n(no backlight, no DDC displays)" } }
    end
    local lvl = level_of(src, idx)
    local okd, displays = pcall(br.ddc_displays)
    local d = (okd and type(displays) == "table" and displays[idx]) or {}
    local n = (okd and type(displays) == "table") and #displays or 0
    local lines
    if src == "backlight" or lvl then
      lines = { { text = "Brightness: "
                  .. (lvl and (math.floor(lvl + 0.5) .. "%") or "N/A")
                  .. "\nvia " .. (src == "backlight" and "backlight"
                                 or ("DDC/CI " .. ddc_label(d, idx))) } }
    else
      -- DDC-only machines: the host lists displays but never reports a level.
      lines = { { text = "Brightness: DDC/CI\nvia " .. ddc_label(d, idx)
                 .. ", level not exposed" } }
    end
    if src == "ddc" and n > 1 then
      table.insert(lines, { text = "click to switch monitor" })
    end
    return lines
  end,

  -- The bar's slider drives a backlight, so only offer it when one exists.
  opens = function(kind)
    if kind == "click" and br.get() ~= nil then
      return { { open = "brightness" } }
    end
    return {}
  end,
}

return wd