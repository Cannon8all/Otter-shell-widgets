# System-Monitor-Combo-Widget

One bar slot that shows **CPU usage, CPU temperature, CPU power draw and
memory usage** together. It is an alternative to listing those readings as
separate widgets:

- **Frees bar slots.** Adding it lets you drop the individual `cpu_load`,
  `cpu_temp` and `memory` entries, and the `cpu-power-widget` entry if you
  were using one, from the bar layout. Useful when the bar's widget slots
  are running out.
- **No separate power widget needed.** The CPU watts group covers
  everything `cpu-power-widget` did: the reading, its tooltip line and the
  cache that repaints the last value straight after a bar reload.
- **Nothing is removed for you.** The native widgets stay installed and
  available; the combo only gives you the option of not listing them.

## What you see

- Four icon + value groups in one slot, in this order: CPU %, CPU °C,
  CPU watts, memory %.
- The CPU %, CPU °C and memory % groups are drawn with the same native
  widget views as the separate widgets, so icons, colours and
  warning/critical thresholds stay exactly as configured (`cpu_load_*`,
  `cpu_temp_*`, `memory_*` in `otter-bar.conf`).
- The CPU watts group is drawn by this widget: it reads the kernel's RAPL
  energy counter and shows the average package draw over the last few
  seconds as a whole number (no decimal), in the theme's accent colour, or
  `n/a` when no counter is readable. After a bar restart or reload the last known draw is repainted
  at once from a small cache file, and live averages resume within a few
  seconds.
- Tooltip: one block with every value stacked below each other: CPU
  usage, load averages, temperature, power draw, RAM, and a Swap line in
  GiB when swap is in use (zram or a disk swap, whichever the kernel
  reports).
- Click popup: the same value block as the hover tooltip, one row per
  line. Middle-click forces a fresh power sample immediately.
- A missing sensor shows `N/A`, never a crash.
- Every group keeps one fixed width: the percentages and the watts each
  reserve room for three digits, so a digit coming or going never changes
  the widget width and never pushes the other bar widgets around.

## Install

1. Copy the folder into the plugins directory:

   ```bash
   cp -r system-monitor-combo-widget ~/.local/share/otter-shell/plugins/
   ```

2. Add it to a bar layout in `~/.config/otter-shell/otter-bar.conf`, and
   drop the entries it replaces, e.g.:

   ```conf
   layout_left = "plugin:system-monitor-combo-widget,network,workspaces"
   ```

   (The widget id must be lowercase: the host only allows lowercase
   letters, digits, `-`, `_` and `.` in plugin names and folder names, so
   the folder is `system-monitor-combo-widget`.)

3. That's it. The bar hot-reloads changed files. Widget status appears
   under Settings → Plugins.

## Requirements

Usage, temperature and memory come from the native system info
(`otter.desktop.sysinfo`), the same data the separate widgets read. The
CPU watts group needs two declared capabilities: `spawn`, to read the RAPL
energy counter, and a scoped `fs-write` grant for one cache file,
`~/.local/share/otter-shell/cpu-power-cache`, which holds only the last
reading and its timestamp so a bar reload can repaint it at once (the
grant also covers reading that file). On machines without a readable
`package-0` counter the group simply shows `n/a`.