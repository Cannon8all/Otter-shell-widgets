# System-Monitor-Combo-Widget

One bar slot that shows **CPU usage, CPU temperature, CPU power draw and
memory usage** together, replacing the three separate `cpu_load`,
`cpu_temp` and `memory` widgets (and the power reading of
`cpu-power-widget`). Useful when the bar's widget slots are running out.

## What you see

- Four icon + value groups in one slot, in this order: CPU %, CPU °C,
  CPU watts, memory %.
- The first three use the same native widget views as the separate
  widgets, so icons, colours and warning/critical thresholds stay exactly
  as configured (`cpu_load_*`, `cpu_temp_*`, `memory_*` in
  `otter-bar.conf`).
- The power group reads the kernel RAPL energy counter and shows the
  average package draw over the last few seconds, in the theme's accent
  colour; `n/a` when no counter is readable.
- Tooltip: CPU load averages, temperature, memory and swap in GiB, and
  the current package draw.
- Click menu: one row per temperature sensor, like the native temperature
  widget.
- A missing sensor shows `N/A`, never a crash.

## Install

1. Copy the folder into the plugins directory:

   ```bash
   cp -r system-monitor-combo-widget ~/.local/share/otter-shell/plugins/
   ```

2. Add it to a bar layout in `~/.config/otter-shell/otter-bar.conf`, e.g.
   replacing the three native entries:

   ```conf
   layout_left = "plugin:system-monitor-combo-widget,plugin:cpu-power-widget,network,workspaces"
   ```

   (The widget id must be lowercase: the host only allows lowercase
   letters, digits, `-`, `_` and `.` in plugin names and folder names, so
   the folder is `system-monitor-combo-widget`.)

3. That's it — the bar hot-reloads changed files. Widget status appears
   under Settings → Plugins.

## Requirements

Usage, temperature and memory come from the native system info
(`otter.desktop.sysinfo`), the same data the separate widgets read. The
power group needs the `spawn` capability (the widget's only declared
capability) to read the RAPL energy counter; nothing is written to disk.
On machines without a readable `package-0` counter the power group simply
shows `n/a`.