-- live-network-widget: a download icon with the download speed in
-- megabits and an upload icon with the upload speed, read from
-- NetworkManager's byte
-- counters with the same EMA smoothing the native widget uses. Hover shows
-- every connection as one block: icon and name, then whether it is
-- connected, the external IP, the internal IP and the DNS servers, in that
-- order, for wired, wireless, VPN and virtual networks alike. Clicking
-- opens on/off buttons for every interface. DNS and the external IP are
-- fetched in the background and cached, so the menu and tooltip never
-- block on the network.

local w = require("otter.ui.widgets")
local host = require("otter.host")
local bar = require("otter.bar")
local timer = require("otter.timer")
local process = require("otter.process")
local log = require("otter.log")
local net = require("otter.desktop.network")

-- Bar config for the three native views, re-read on bar reload.
local c = bar.config("network")

local DOWN = "\239\128\154"   -- circled down arrow, outlined style like the
local UP = "\239\128\155"     -- combo widget's icons
local FONT_SIZE = 10          -- a touch smaller than the combo digits so
-- the two stacked rows sit lighter in the bar height
local LEAD = 4
                               -- bar's gap this lands the ink-to-ink
                               -- boundary on the standard 16px
local GAP = 3                 -- px between icon and value, like the combo
local TRAIL = -7               -- the widget claims seven pixels less than it
-- draws: at a full four-digit reading the digits end five pixels short of
-- the workspaces chip instead of thirteen, and the bar does not clip the
-- overflow. The fixed four-digit slots still keep the chip from moving
-- while traffic changes.
local TTL_MS = 600000         -- cache life for external IP and DNS (10 min)

-- Category icons, verified to render in the bar font stack: a plain
-- horizontal bar for wired, the antenna bars for wireless, a lock for VPN
-- and an outlined rectangle for virtual networks.
local ICON = {
    wired = "\226\150\172",              -- horizontal bar
    wireless = "\240\159\147\182",       -- antenna bars (colour emoji)
    vpn = "\240\159\148\178",            -- lock
    virtual = "\226\150\173",            -- outlined rectangle
}

-- ---- throughput ---------------------------------------------------------
-- Exponential smoothing weighted by elapsed seconds instead of by sample
-- count, so a daemon burst and the two second poll count the same amount
-- of time. The filter is deliberately short (time constant ~2.5 s): a
-- speed test peak has to reach the digits within a few seconds, and the
-- calm comes from the two second window and the hysteresis below, not
-- from a slow filter hiding the real rate.
local prev_rx, prev_tx, prev_ms, ema_rx, ema_tx = 0, 0, 0, 0, 0
local rx_mbps, tx_mbps = 0, 0
local EMA_TAU = 2.5            -- seconds to ~63% of a new true rate

local function sample(rx_now, tx_now, now_ms)
    now_ms = now_ms or timer.now_ms()
    local dt = prev_ms > 0 and now_ms - prev_ms or 0
    local drx = math.max(0, rx_now - prev_rx)
    local dtx = math.max(0, tx_now - prev_tx)
    prev_rx, prev_tx, prev_ms = rx_now, tx_now, now_ms
    local raw_rx, raw_tx = 0, 0
    if dt > 0 then
        raw_rx = drx * 1000 / dt
        raw_tx = dtx * 1000 / dt
    end
    local a = 1 - math.exp(-1 / EMA_TAU)
    if ema_rx == 0 and ema_tx == 0 then
        ema_rx, ema_tx = raw_rx, raw_tx
    else
        local f = (1 - a) ^ (dt / 1000)
        ema_rx = raw_rx * (1 - f) + ema_rx * f
        ema_tx = raw_tx * (1 - f) + ema_tx * f
    end
    -- bytes per second to megabits per second
    rx_mbps = ema_rx * 8 / 1000000
    tx_mbps = ema_tx * 8 / 1000000
end

-- ---- async lookups (DNS servers, external IP) ---------------------------

local dns_cache = {}          -- iface -> { value = "1.1.1.1, 8.8.8.8", at = ms }
local ext_cache = nil         -- { value = "1.2.3.4", at = ms }
local dns_busy, ext_busy = {}, false

local function now_ms() return timer.now_ms() end

local function dns_of(iface)
    local e = dns_cache[iface]
    return e and e.value or nil
end

local function refresh_dns(iface)
    if dns_busy[iface] then return end
    local e = dns_cache[iface]
    if e and e.value and now_ms() - e.at < TTL_MS then return end
    dns_busy[iface] = true
    process.spawn({ "nmcli", "-g", "IP4.DNS", "device", "show", iface },
        function(code, out)
            dns_busy[iface] = nil
            if code == 0 and out and #out > 0 then
                local lines = {}
                for line in out:gmatch("[^\r\n]+") do lines[#lines + 1] = line end
                local value = table.concat(lines, ", ")
                local old = dns_cache[iface]
                dns_cache[iface] = { value = value, at = now_ms() }
                -- A frame is earned only when the answer actually changed.
                if not old or old.value ~= value then host.redraw() end
            else
                local old = dns_cache[iface]
                dns_cache[iface] = { value = "n/a", at = now_ms() }
                if not old or old.value ~= "n/a" then host.redraw() end
            end
        end)
end

local function refresh_external()
    if ext_busy then return end
    if ext_cache and ext_cache.value and now_ms() - ext_cache.at < TTL_MS then return end
    ext_busy = true
    process.spawn({ "curl", "-4", "-s", "--max-time", "5", "https://api.ipify.org" },
        function(code, out)
            ext_busy = false
            local v = out and out:gsub("%s+$", "")
            local value = (code == 0 and v and #v > 0) and v or "n/a"
            local old = ext_cache
            ext_cache = { value = value, at = now_ms() }
            if not old or old.value ~= value then host.redraw() end
        end)
end

-- Kick the lookups for everything currently connected; called on load and
-- whenever the tooltip or menu finds a stale cache.
local function kick_lookups()
    local ok, conns = pcall(net.connections)
    if not ok or type(conns) ~= "table" then return end
    for _, cn in ipairs(conns) do
        if cn.iface and cn.iface ~= "" then refresh_dns(cn.iface) end
    end
    refresh_external()
end

-- ---- grouping -----------------------------------------------------------

local function classify(cn)
    if cn.vpn then return "vpn" end
    if cn.type == "wifi" then return "wireless" end
    if cn.type == "ethernet" then return "wired" end
    return "virtual"
end

local ORDER = { "wired", "wireless", "vpn", "virtual" }

-- Interfaces we have ever seen stay listed even when they are off, so
-- switching one off in the menu does not make it disappear.
local known = {}
local current = {}

local function refresh_known()
    local ok, conns = pcall(net.connections)
    if not ok or type(conns) ~= "table" then return end
    current = {}
    for _, cn in ipairs(conns) do
        local iface = cn.iface
        if iface and iface ~= "" then
            current[iface] = cn
            known[iface] = { name = cn.name, type = cn.type, vpn = cn.vpn }
        end
    end
end

local function iface_entry(iface)
    local meta = known[iface]
    local cn = current[iface]
    if cn then return cn end
    -- not in the current connections: it is off, keep its last known name
    return { iface = iface, name = meta.name, type = meta.type, vpn = meta.vpn }
end

local function grouped()
    refresh_known()
    local g = {}
    local names = {}
    for iface in pairs(known) do names[#names + 1] = iface end
    table.sort(names)
    for _, iface in ipairs(names) do
        local cn = iface_entry(iface)
        local cat = classify(cn)
        g[cat] = g[cat] or {}
        table.insert(g[cat], cn)
    end
    return g
end

local function is_on(cn)
    return (cn.active_path or "") ~= "" and (cn.device_state == 100 or cn.device_state == nil)
end

-- ---- interface on/off ---------------------------------------------------

local function set_interface(iface, want_on)
    if not iface or iface == "" then return end
    if want_on then
        process.spawn({ "nmcli", "device", "connect", iface },
            function(code) log.info("live-network: connect " .. iface .. " rc=" .. code) end)
        return
    end
    -- prefer the native deactivation when we know the active connection path
    local ok, conns = pcall(net.connections)
    if ok and type(conns) == "table" then
        for _, cn in ipairs(conns) do
            if cn.iface == iface and (cn.active_path or "") ~= "" then
                local okd = pcall(net.deactivate, cn.active_path)
                if okd then return end
            end
        end
    end
    process.spawn({ "nmcli", "device", "disconnect", iface },
        function(code) log.info("live-network: disconnect " .. iface .. " rc=" .. code) end)
end

-- ---- drawing ------------------------------------------------------------

local function text_w(s, size)
    local ok, v = pcall(w.text_width, s, size)
    if ok and type(v) == "number" and v > 0 then return v end
    return #s * size * 0.72 + 4
end

local function fmt_rate(mbps)
    -- Whole megabits, up to four integer digits ("9999"); the slot
    -- reserves that worst case, so the icons never move.
    return string.format("%.0f", mbps)
end

-- Fixed value slots: the icons and the slot boundaries never move, only
-- the digits inside them change. A slot is as wide as the widest string
-- fmt_rate can print: four integer digits ("9999"); a reading wider than
-- that still grows the allocation once.
local width = 0
local SLOT = text_w("9999", FONT_SIZE)
local function sw(s)
    return math.max(text_w(s, FONT_SIZE), SLOT)
end
local function content_width(s1, s2)
    -- The two groups stack vertically, so the allocation is the wider row
    -- plus the lead and the trailing air, not the sum of both.
    local rw = text_w(DOWN, FONT_SIZE) + GAP + sw(s1)
    local uw = text_w(UP, FONT_SIZE) + GAP + sw(s2)
    return LEAD + math.max(rw, uw) + TRAIL
end

-- The native status() aggregate sums every connected device, so a bridge
-- or VM tap carries its internal traffic into the reading, and a tap whose
-- cumulative counters join the aggregate after a flap spends them as one
-- sample of traffic: hundreds of megabits of phantom upload. The physical
-- device's own sysfs counters are the honest source; the aggregate stays
-- as the fallback when sysfs cannot be read.
local VIRT = { lo = true, virbr = true, vnet = true, tap = true, docker = true,
    ["br-"] = true, p2p = true, vmnet = true, tun = true }

local function virtual_name(name)
    for pre in pairs(VIRT) do
        if name:sub(1, #pre) == pre then return true end
    end
    return false
end

local function pick_device()
    local ok, conns = pcall(net.connections)
    if not ok or type(conns) ~= "table" then return nil end
    local best
    for _, cn in ipairs(conns) do
        local iface = cn.iface
        if iface and iface ~= "" and not virtual_name(iface) and is_on(cn) then
            local cat = classify(cn)
            if cat == "wired" then return iface end
            if not best and (cat == "wireless" or cat == "vpn") then best = iface end
        end
    end
    return best
end

-- The widget sandbox has no file access, so the counters arrive through
-- spawn callbacks and rest in stat_cache until the next poll reads them.
local stat_cache = nil        -- { iface, rx, tx, ms }
local stat_busy = false

local function refresh_counters(iface)
    if stat_busy then return end
    stat_busy = true
    local base = "/sys/class/net/" .. iface .. "/statistics/"
    process.spawn({ "sh", "-c", "cat " .. base .. "rx_bytes " .. base .. "tx_bytes" },
        function(code, out)
            stat_busy = false
            if code ~= 0 or not out then return end
            local rx, tx = out:match("(%d+)%s+(%d+)")
            if not rx then return end
            stat_cache = { iface = iface, rx = tonumber(rx), tx = tonumber(tx),
                ms = timer.now_ms() }
        end)
end

local prev_dev
local function poll()
    local dev = pick_device()
    local rx, tx, ms
    if dev then
        -- Ask for the counters every poll; the sample below reads whatever
        -- the last callback left behind, so a missing or stale spawn never
        -- freezes the reading on one pair of values.
        refresh_counters(dev)
        local cch = stat_cache
        if not cch or cch.iface ~= dev then return end
        rx, tx, ms = cch.rx, cch.tx, cch.ms
    else
        local s = net.status()
        if not s or not s.available then return end
        dev = "aggregate"
        rx, tx = s.rx_bytes, s.tx_bytes
        ms = timer.now_ms()
    end
    if dev ~= prev_dev then
        -- Counters of two devices are not comparable: park this sample
        -- instead of spending a jump as one sample of traffic.
        if dev ~= "aggregate" then
            log.info("live-network: throughput from " .. dev)
        end
        prev_dev, prev_rx, prev_tx, prev_ms = dev, rx, tx, ms
        ema_rx, ema_tx = 0, 0
        disp_rx, disp_tx = 0, 0
        return
    end
    sample(rx, tx, ms)
end

-- A frame costs a wakeup and a repaint only when the printed digits
-- actually change; an idle line repaints nothing.
-- The shown value holds inside a small band of its own size: at least a
-- megabit, two percent of the reading at speed, so a digit only moves
-- when the line really moved while the number still tracks a true rate
-- within a few percent at any size.
local disp_rx, disp_tx = 0, 0

local function damp(cur, target)
    if math.abs(target - cur) >= math.max(1, 0.02 * math.abs(cur)) then
        return target
    end
    return cur
end

local last_sig = ""
local function tick()
    poll()
    disp_rx, disp_tx = damp(disp_rx, rx_mbps), damp(disp_tx, tx_mbps)
    local sig = fmt_rate(disp_rx) .. "|" .. fmt_rate(disp_tx)
    if sig ~= last_sig then host.redraw() end
end

local function fill()
    poll()
end
fill()
net.subscribe(tick)
-- Stats ticks alone leave the reading stale between network events, so
-- the poll runs on its own two second beat: half the repaint rate of the
-- native widget and a longer window per rate, which is what stops the
-- digits dancing.
timer.every(2000, tick)
timer.after(1200, kick_lookups)
timer.every(TTL_MS, kick_lookups)

return {
    measure = function(max_w, max_h)
        -- First frame has no readings yet; the idle guess is replaced by
        -- the real one as soon as draw runs.
        return (width > 0 and width) or content_width("0", "0"), max_h
    end,

    draw = function(wd, h)
        sd.begin(wd, h)
        sd.rect(0, 0, wd, h, 0x00000000)
        sd.hit(1)
        local col = c.color
        -- Pack the two groups tight from a small lead and grow the
        -- allocation to the widest reading ever seen, so the right edge
        -- never carries a column of reserved air.
        local s1 = fmt_rate(disp_rx)
        local s2 = fmt_rate(disp_tx)
        last_sig = s1 .. "|" .. s2
        local need = content_width(s1, s2)
        if need > width then
            width = need
            host.redraw()
        end
        local wD = text_w(DOWN, FONT_SIZE)
        local wU = text_w(UP, FONT_SIZE)
        -- Two rows stacked in the bar height: upload on top, download on
        -- the bottom. Each row's origin keeps the font's ink offset, and
        -- the pair is centred on the bar, so it re-centres at any height.
        local y_bot = math.floor(h / 2) - 2
        local y_top = y_bot - (FONT_SIZE + 3)
        sd.text(LEAD, y_top, UP, FONT_SIZE, c.upload_color or col)
        -- The circle glyphs run two pixels taller than the digits, so the
        -- value text drops one pixel to sit centred on its icon instead of
        -- sharing the icon's top edge.
        sd.text(LEAD + wU + GAP, y_top + 1, s2, FONT_SIZE, col)
        sd.text(LEAD, y_bot, DOWN, FONT_SIZE, c.download_color or col)
        sd.text(LEAD + wD + GAP, y_bot + 1, s1, FONT_SIZE, col)
        sd.finish()
    end,

    tooltip = function()
        local g = grouped()
        local ext = (ext_cache and ext_cache.value) or "..."
        local out = {}
        for _, cat in ipairs(ORDER) do
            local list = g[cat]
            if list then
                for _, cn in ipairs(list) do
                    local icon = ICON[cat]
                    local state = is_on(cn) and "connected" or "not connected"
                    local ip = (cn.ip and cn.ip ~= "") and cn.ip or "n/a"
                    local dns = dns_of(cn.iface) or "..."
                    -- one block per interface: icon and name, then the five
                    -- values, each on its own line
                    out[#out + 1] = icon .. " " .. (cn.name or cn.iface or cat)
                    out[#out + 1] = "  " .. state
                    out[#out + 1] = "  external ip: " .. ext
                    out[#out + 1] = "  internal ip: " .. ip
                    out[#out + 1] = "  dns adress: " .. dns
                    out[#out + 1] = ""
                end
            end
        end
        if #out == 0 then out[#out + 1] = "No connections" end
        return { { text = table.concat(out, "\n") } }
    end,

    menu = function()
        local g = grouped()
        local items = {}
        for _, cat in ipairs(ORDER) do
            local list = g[cat]
            if list then
                items[#items + 1] = {
                    kind = "item", id = "cat:" .. cat, label = ICON[cat] .. " " .. cat,
                    depth = 0, enabled = "0",
                }
                for _, cn in ipairs(list) do
                    local on = is_on(cn)
                    items[#items + 1] = {
                        kind = "item", id = "toggle:" .. (cn.iface or cn.name),
                        label = "  " .. (cn.name or cn.iface) .. " - " .. (on and "on" or "off"),
                        depth = 1, toggle = "1", checked = on and "1" or "0",
                        enabled = "1",
                    }
                end
            end
        end
        return items
    end,

    menu_activate = function(id)
        if type(id) == "string" and id:match("^toggle:") then
            local iface = id:match("^toggle:(.+)$")
            local ok, conns = pcall(net.connections)
            if ok and type(conns) == "table" then
                for _, cn in ipairs(conns) do
                    if (cn.iface or cn.name) == iface then
                        set_interface(iface, not is_on(cn))
                        break
                    end
                end
            end
        end
        return { close = "1" }
    end,
}