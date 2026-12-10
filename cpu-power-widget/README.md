# cpu-power-widget

A bar widget for Otter Shell that shows the **live CPU package power draw
in watts** (e.g. `73.4 W`), sampled from the kernel's RAPL power counter
every 3 seconds. Compatible with both Intel and AMD CPUs.

## What you see

- Icon plus live wattage, e.g. `73.4 W`. Shows `n/a` when the machine has
  no readable power counter.
- Icon and value use the theme's accent colour and follow palette/preset
  changes live.
- Click the widget for an immediate reading. The tooltip shows the exact
  wattage and the averaging window.
- The last reading is briefly remembered, so a theme change repaints
  instantly instead of flashing `n/a`.

## Install

1. Copy the folder into the plugins directory:

   ```bash
   cp -r cpu-power-widget ~/.local/share/otter-shell/plugins/
   ```

2. Add it to a bar layout in `~/.config/otter-shell/otter-bar.conf`:

   ```conf
   layout_right = "plugin:cpu-power-widget,clock"
   ```

3. That's it — the bar hot-reloads changed files. Widget status and
   failure counts appear under Settings → Plugins. No extra policy setup
   is needed; the widget is enabled by default.

## Options

All in `init.lua`:

- `MAX_WATTS` — the CPU's TDP (e.g. `105`). When set, icon and value turn
  the theme's warning colour above 60% of it and danger above 85%. Leave
  as `nil` to keep the neutral accent colour.
- `SAMPLE_MS` — sampling window in milliseconds; longer readings are
  smoother.
- `ICON_CANDIDATES` — icon names tried in order; the first one your icon
  theme has wins. Defaults: `xsi-power-symbolic`,
  `xsi-physics-watts-symbolic`, `xsi-thunderbolt-symbolic`,
  `xsi-cpu-symbolic`. Use names from a system icon theme (hicolor and up).

## Requirements

- A kernel exposing RAPL: `/sys/class/powercap/` with a `package-0`
  domain. Intel: built in. AMD: needs the `amd_energy` (or RAPL) module
  loaded. Quick check:

  ```bash
  for d in /sys/class/powercap/*; do cat "$d/name" 2>/dev/null; done
  ```

- RAPL package energy is an estimate from the platform's counters —
  good enough to tell whether the CPU is working hard, not a lab
  measurement.

## Possible future improvements

- Host-side: a package-power field in `otter.desktop.sysinfo` (like the
  existing `cpu` and `temperature` fields) would let the widget read the
  counter in-process and drop its shell probe entirely.
- Widget-side: throttling the cache writes would save almost nothing and
  risks stale readings after a theme reload, so it is left as is.