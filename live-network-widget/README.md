# Live Network Widget

A bar widget that shows live network throughput on the bar and
describes every connection when you hover over it.

The widget draws a down arrow with the download speed in megabits per
second and an up arrow with the upload speed. Speeds come from
NetworkManager's byte counters with smoothed averaging, the same approach
the stock network widget uses.

Hover to see every connection grouped into four categories:

- Wired network
- Wireless network
- VPN connections
- Virtual networks, such as the bridges VM software creates

Each entry is listed as one block, icon and name first, then the
connected state, the external IP, the internal IP and the DNS servers,
each on its own line. The external IP is fetched once over HTTPS and
cached for ten minutes. DNS lookups use `nmcli`, so NetworkManager must
be running, which it is whenever this widget shows a link.

## Requirements

- otter-bar with Lua widget support
- NetworkManager
- `nmcli` and `curl` on the path
- The widget declares the `network` and `spawn` capabilities

## Install

Copy `init.lua` and `plugin.toml` into
`~/.local/share/otter-shell/plugins/live-network-widget/` and add
`plugin:live-network-widget` to `layout_left` in the bar config, replacing
the stock `network` entry if you want it instead of the built-in one.
Restart the bar.

## Notes

- The external IP and DNS servers are fetched in the background and
  cached, so the tooltip opens instantly. A fresh value shows as
  three dots until the first fetch completes.
- Speeds are smoothed like the native widget, so a short burst reads a
  little lower than its peak.
- The widget keeps one fixed width, so changing speeds never push the
  other bar widgets around.
- The widget has no click action. There is no password prompt or Wi-Fi
  panel here; those stay on the stock widget if you keep it installed.