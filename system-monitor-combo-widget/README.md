# System-Monitor-Combo-Widget

One bar slot that shows **CPU usage, CPU temperature and memory usage**
together, replacing the three separate `cpu_load`, `cpu_temp` and `memory`
widgets. Useful when the bar's widget slots are running out.

## What you see

- Three icon + value groups in one slot: CPU %, CPU °C, memory %.
- Drawn with the same native widget views as the separate widgets, so
  icons, colours and warning/critical thresholds stay exactly as configured
  (`cpu_load_*`, `cpu_temp_*`, `memory_*` in `otter-bar.conf`).
- Tooltip: CPU load averages, temperature, memory and swap in GiB.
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

None beyond the native system info (`otter.desktop.sysinfo`) — the same
data the separate `cpu_load`, `cpu_temp` and `memory` widgets read. No
capabilities are declared: nothing is spawned, nothing is written to disk.