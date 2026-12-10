# cpu-power-widget — Otter Shell bar widget

A small Lua bar widget for Otter Shell that shows the **live CPU package
power draw in watts** (e.g. `73.4 W`).

The plugin host has no wattage API, so the widget reads the kernel's RAPL
energy counter directly from sysfs
(`/sys/class/powercap/*/energy_uj` for the `package-0` domain), keeps the
previous sample in widget state, and computes the average draw over the
sampling window in Lua. Verified working on this machine (AMD Ryzen 9
5950X): measured ~73 W at idle-ish load via the counter delta.

- Shows `n/a` in the theme's `muted` role when no RAPL package counter
  exists or is readable.
- Samples every 2 s; redraws only when the reading changes, so it stays
  idle-cost-free per the plugin-host contract.
- Click the widget to force an immediate sample.
- Tooltip shows the exact wattage and the averaging window.
- All colours follow the theme — no hard-coded hex. The icon is a
  lightning-bolt glyph (`xsi-thunderbolt-symbolic` from hicolor); change
  `ICON_CANDIDATES` at the top of `init.lua` to another hicolor name,
  e.g. `xsi-cpu-symbolic` (chip), `xsi-power-symbolic` (power ring),
  `xsi-physics-watts-symbolic` (watts symbol). Candidates resolve in
  order; unresolvable names are skipped, never fatal. Note: with
  `icon_theme = ""` only the hicolor namespace resolves (Papirus and
  Adwaita names fall through), and the bar's icon rasteriser only
  searches system paths (its `XDG_DATA_DIRS`), so user-installed icons
  under `~/.local/share` will not render.
- Icon and value share one status role, like the other system-monitor
  widgets: theme `accent` normally; set `MAX_WATTS` to the CPU's TDP
  (e.g. `105`) and both switch to theme `warning` above 60% of it and
  `danger` above 85%.
- Because every colour is a theme role and the widget subscribes to
  theme changes, switching palette or preset re-colours it live.
- The last reading is cached in
  `~/.local/share/otter-shell/cpu-power-cache` (the `fs-write` root in the
  manifest). A theme change reloads the widget module and wipes state; the
  cache lets the reload repaint immediately with the last value in the new
  colours instead of flashing `n/a` until the next probe. Readings older
  than 10 s are ignored as stale.

## Files

```
cpu-power-widget/
├── plugin.toml    manifest: kind = "widget", capabilities = ["spawn", fs-write root]
├── init.lua       measure / draw / event / tooltip exports + sampling
└── README.md      this file
```

## Install

1. Copy the directory into the plugin search root:

   ```bash
   cp -r cpu-power-widget ~/.local/share/otter-shell/plugins/
   ```

   While developing, skip the copy and point the host at this folder:

   ```bash
   export OTTER_PLUGIN_PATH=/home/cannonball/Documents/Strata/Workspace
   ```

2. Add it to a bar layout in `~/.config/otter-shell/otter-bar.conf`:

   ```conf
   layout_right = "plugin:cpu-power-widget,clock"
   ```

3. Policy: nothing to do by default — the plugin is enabled unless
   `~/.config/otter-shell/plugins.conf` says otherwise, and with no
   `_capabilities` key the policy grants everything declared. To narrow:

   ```conf
   cpu-power-widget_enabled = true
   cpu-power-widget_capabilities = spawn, fs-write:~/.local/share/otter-shell/cpu-power-cache
   ```

The host hot-reloads the widget when its files change. Check
Settings → Plugins for host status and failure counts.

## Requirements

- A kernel exposing RAPL: `/sys/class/powercap/` with a `package-0` domain.
  Intel: built in. AMD: needs the `amd_energy` or RAPL module loaded
  (this machine already had it). Quick check:

  ```bash
  for d in /sys/class/powercap/*; do cat "$d/name" 2>/dev/null; done
  ```

- Note: RAPL package energy is an estimate from the platform's counters —
  accurate enough for "is my CPU working hard", not a lab measurement.

## Validate and pack

With the plugin factory installed (`pikman install otter-plugin-factory`):

```bash
opf build          # syntax-check every .lua file
opf check          # validate manifest + contract in a sandbox
opf pack           # → dist/plugins/cpu-power-widget/
opf check --build  # pack, then check the packed copy
```

`opf check` runs with inert process modules, so the real sysfs read can
only be exercised in the bar itself.