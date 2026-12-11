-- Brightness widget for machines without a panel backlight: desktops driving
-- external monitors. The stock brightness widget reads and adjusts the sysfs
-- backlight and hides itself when there is none; this one falls back to DDC/CI
-- so external-monitor brightness is still readable and scroll-adjustable.
--
-- Source choice: the backlight when one exists (br.get() non-nil), otherwise
-- the selected display from br.ddc_displays(), adjusted with
-- br.adjust_ddc(index, delta) on a 1-based index. Scroll steps 5% per tick
-- with the same 50 ms debounce as the native widget. On DDC-only machines a
-- left click opens a menu listing the detected displays with radio markers,
-- since some monitors ignore writes and the user needs a way to point the
-- widget at one that responds. The hover text names the level and where it
-- comes from; a left click opens the bar's brightness slider when a backlight
-- exists.
local w = require("otter.ui.widgets")
local theme = require("otter.theme")
local host = require("otter.host")
local br = require("otter.desktop.brightness")
local timer = require("otter.timer")
local log = require("otter.log")
local process = require("otter.process")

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

-- Entries carry names like "MFG:MODEL:#serial"; dropping the serial and
-- turning the colon into a space reads better in a tooltip.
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

-- The host's DDC path is write-only: get() reads backlights and the
-- ddc_displays entries carry no level. Read the panel's own VCP 10 value
-- through ddcutil instead, cached so hover costs a process only when the
-- cached value goes stale. Reads are one-shot, never a poll: an idle widget
-- spawns nothing.
local LEVEL_TTL_S = 10
local level_cache = {}

local function refresh_level(idx)
  local okd, displays = pcall(br.ddc_displays)
  if not okd or type(displays) ~= "table" then return end
  local d = displays[idx]
  if type(d) ~= "table" or not d.bus then return end
  process.spawn({ "ddcutil", "getvcp", "10", "--bus", tostring(d.bus) },
    function(code, out)
      if code ~= 0 or type(out) ~= "string" then
        -- ddcutil missing, permission denied or a dead bus: say so in the
        -- plugin log instead of failing silently.
        log.warn("brightness widget: level read failed",
                 tostring(code), tostring(out):sub(1, 80))
        return
      end
      local v = out:match("current value =%s+(%d+)")
      if v then
        level_cache[idx] = { value = tonumber(v), at = timer.now_ms() }
        log.info("brightness widget: ddc", idx, "level", v)
      end
    end)

end

-- Cached level for a display, or nil when never read or gone stale.
local function cached_level(idx)
  local c = level_cache[idx]
  if not c then return nil end
  if timer.now_ms() - c.at >= LEVEL_TTL_S * 1000 then return nil end
  return c.value
end

-- Selected DDC display, 1-based. The click menu switches it.
local target = 1

-- The active source: "backlight", "ddc" (index into ddc_displays) or nil.
-- Every host call is guarded: a throw on one machine must not unload the
-- plugin, and hosts differ in what they return for a missing backlight.
local function source()
  local okg, lvl = pcall(br.get)
  if okg and lvl ~= nil then return "backlight" end
  local ok, displays = pcall(br.ddc_displays)
  if ok and type(displays) == "table" and #displays > 0 then
    return "ddc", math.min(math.max(target, 1), #displays)
  end
  return nil
end

-- Current level, or nil when the source cannot report one.
local function level_of(src, idx)
  if src == "backlight" then
    local okg, lvl = pcall(br.get)
    if okg then return lvl end
  end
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
  -- its rapid repeats. Selection of the DDC target lives in the click menu
  -- below, since a left click on a widget that exports menu never reaches
  -- event.
  event = function(kind)
    local d = kind == "scroll_up" and STEP
              or (kind == "scroll_down" and -STEP or nil)
    if not d or cooling then return end
    local src, idx = source()
    if not src then return end
    cooling = true
    timer.after(DEBOUNCE_MS, function() cooling = false end)
    local ok, res
    if src == "backlight" then
      ok, res = pcall(br.adjust, d)
      res = ok and res ~= nil
    else
      ok, res = pcall(br.adjust_ddc, idx, d)
      res = ok and res
    end
    if res then
      host.redraw()
      -- Read the panel back so the tooltip shows the applied truth, not the
      -- delta we asked for. Panels with laggy readback apply the delta twice;
      -- the readback is what the tooltip ends up showing.
      if src == "ddc" then refresh_level(idx) end
    else
      -- Surface real write failures in the Settings plugin log. Monitors that
      -- silently ignore writes still report success, so this catches the other
      -- half of the failure space: no permission, offline panel, bad bus.
      log.warn("brightness widget: write failed on",
               src == "ddc" and ("ddc display " .. idx) or "backlight",
               tostring(ok), tostring(res))
    end
  end,

  tooltip = function()
    local src, idx = source()
    if not src then
      return { { text = "Brightness: unavailable\n(no backlight, no DDC displays)" } }
    end
    local lvl = level_of(src, idx)
    if src == "ddc" then
      -- Host exposes no DDC level; use the cached ddcutil read and kick a
      -- fresh one when the cache went stale, so the next hover shows it.
      lvl = lvl or cached_level(idx)
      if not lvl then refresh_level(idx) end
    end
    local okd, displays = pcall(br.ddc_displays)
    local d = (okd and type(displays) == "table" and displays[idx]) or {}
    local n = (okd and type(displays) == "table") and #displays or 0
    -- The host shows one tooltip record, so every line joins into one text.
    local text
    if src == "backlight" or lvl then
      text = "Brightness: "
          .. (lvl and (math.floor(lvl + 0.5) .. "%") or "N/A")
          .. "\nvia " .. (src == "backlight" and "backlight"
                         or ("DDC/CI " .. ddc_label(d, idx)))
    else
      -- DDC-only machines: the host lists displays but never reports a level.
      text = "Brightness: DDC/CI\nvia " .. ddc_label(d, idx)
          .. ", level not exposed"
    end
    if src == "ddc" and n > 1 then
      text = text .. "\nclick to choose monitor"
    end
    return { { text = text } }
  end,

  -- Click menu on DDC-only machines: one radio item per detected display,
  -- the driven one checked. Built fresh on every open so a hot-plugged
  -- monitor shows up.
  menu = function()
    local src = source()
    if src ~= "ddc" then return {} end
    local okd, displays = pcall(br.ddc_displays)
    if not okd or type(displays) ~= "table" then return {} end
    local items = {}
    for i, d in ipairs(displays) do
      items[#items + 1] = {
        kind = "item", id = tostring(i), label = ddc_label(d, i),
        depth = "0", enabled = "1", submenu = "0", selected = "0",
        open = "0", toggle = "radio", checked = (i == target) and "1" or "0",
      }
    end
    return items
  end,

  -- Selecting an item points the widget at that display and closes the menu.
  menu_activate = function(id)
    local n = tonumber(id)
    if n then
      target = n
      host.redraw()
      refresh_level(n)
    end
    return { { close = "1" } }
  end,

  -- Per click: the bar's brightness slider when a backlight exists, the
  -- monitor menu on DDC-only machines with a choice to make, and nothing
  -- otherwise.
  opens = function(kind)
    if kind ~= "click" then return {} end
    if br.get() ~= nil then return { { open = "brightness" } } end
    local src = source()
    if src == "ddc" then
      local okd, displays = pcall(br.ddc_displays)
      if okd and type(displays) == "table" and #displays > 1 then
        return { { open = "menu", anchor = "hit" } }
      end
    end
    return {}
  end,
}

-- One read shortly after load so the first hover already shows a level.
-- Single shot; later reads happen on hover, selection and writes only.
timer.after(1500, function()
  local src, idx = source()
  if src == "ddc" then refresh_level(idx) end
end)

return wd