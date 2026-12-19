# Otter-shell widgets

A collection of widgets for the otter-shell bar, each in its own
folder with the plugin metadata, a README and, where it needs helper
scripts, the scripts themselves.

| Widget | What it does |
| --- | --- |
| cpu-power-widget | Live CPU package power draw in watts from the kernel RAPL counters |
| live-network-widget | Live download and upload in megabits with per-interface on/off controls |
| niri-anim-widget | Pick the niri animation preset from a bar menu, keeping the switcher OSD |
| system-monitor-combo-widget | CPU usage, CPU temperature, memory usage and CPU power draw in a single bar slot |

## Install

From a checkout of this repo:

    ./install.sh

The script copies every widget folder into
`~/.local/share/otter-shell/plugins` and puts the two niri switcher
scripts into `~/.local/bin`. It never edits `otter-bar.conf`; it
reports which widgets are not in a layout line yet so you can place
them where you want. It is safe to run again. Set `OTTER_PLUGIN_DIR`
to install somewhere other than the default plugins directory. Restart
the bar afterwards to pick the widgets up.

## Requirements

Each widget lists its own requirements in its README. In short: an
otter-shell bar with plugin support for all of them, plus per widget
network access to `nmcli` and `curl` for live-network-widget, and the
niri compositor with an animations folder plus the switcher scripts
for niri-anim-widget.

## Layout

- `<widget>/init.lua` the widget itself
- `<widget>/plugin.toml` name, kind, description and capabilities
- `<widget>/README.md` what it does, install and requirements
- `niri-anim-widget/scripts/` the switcher scripts the widget shells
  out to
- `install.sh` installs everything above into a live bar setup