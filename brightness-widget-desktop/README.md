# Brightness widget (desktop)

A bar widget that shows and adjusts screen brightness on machines without a
panel backlight, such as a desktop driving external monitors. The stock
brightness widget reads the sysfs backlight and hides itself entirely when
there is none; this one falls back to DDC/CI so external monitors stay
usable.

## What you see

- A sun icon in the bar, with the theme's brightness colours. No room is
  taken at all when the machine has neither a backlight nor a DDC/CI display.
- Hover shows the level and its source: for example `Brightness: 62%` with
  `via DDC/CI DP-1` or `via backlight`. With neither source available it
  says so instead of guessing.
- Scroll up or down changes brightness by 5% per tick, with the same short
  debounce as the stock widget so a fast flick does not jump.
- A left click opens the bar's brightness slider, but only when a real
  backlight exists; on a DDC-only machine the slider would do nothing, so
  the click is ignored.

## How it picks a source

- The backlight first, when one exists, exactly like the stock widget.
- Otherwise the first DDC/CI display the system reports, adjusted through
  the DDC/CI path. With several monitors it drives the first one reported.
- Sources are re-checked on every interaction, so plugging a monitor in or
  out needs no bar restart.

## Requirements

- The `brightness` capability, granted in the manifest. Reads need nothing
  beyond it; changes go through the same backlight or DDC/CI paths the stock
  widget and the bar slider use.
- DDC/CI support on the machine itself: the monitor, the cable and the
  display port all have to allow DDC/CI, and the system needs a way to talk
  to it (the shell uses ddcutil when it is installed).

## Install

Copy the folder into `~/.local/share/otter-shell/plugins/`, then add
`plugin:brightness-widget-desktop` to a layout entry in
`~/.config/otter-shell/otter-bar.conf` and restart the bar.