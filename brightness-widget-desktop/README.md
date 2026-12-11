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
  `via DDC/CI DP-1` or `via backlight`. On DDC/CI monitors the level is read
  from the panel itself and cached for a few seconds, so the number is the
  panel's real value rather than the delta that was requested. With neither
  source available it says so instead of guessing.
- Scroll up or down changes brightness by 5% per tick, with the same short
  debounce as the stock widget so a fast flick does not jump.
- On a DDC-only machine a left click opens a menu listing the detected
  monitors, with a radio marker on the one the widget drives; picking an
  entry switches the target. This matters because some monitors ignore
  brightness writes entirely. The hover names the current target and adds a
  "click to choose monitor" hint when there is a choice.
- When a real backlight exists, a left click opens the bar's brightness
  slider instead.

## How it picks a source

- The backlight first, when one exists, exactly like the stock widget.
- Otherwise the selected DDC/CI display, adjusted through the DDC/CI path.
  The selection starts at the first display reported, and a left click opens
  the monitor menu when several are present.
- Sources are re-checked on every interaction, so plugging a monitor in or
  out needs no bar restart.

## Requirements

- The `brightness` capability, granted in the manifest. Reads need nothing
  beyond it; changes go through the same backlight or DDC/CI paths the stock
  widget and the bar slider use.
- The `spawn` capability, also granted, used only to run `ddcutil getvcp`
  for the hover level readback described below. It launches nothing else,
  and nothing is spawned on a timer.
- DDC/CI support on the machine itself: the monitor, the cable and the
  display port all have to allow DDC/CI, and the system needs a way to talk
  to it (the shell uses ddcutil when it is installed).

## Monitor compatibility

- The widget adapts to whatever the host reports. The host's DDC path is
  write-only, so the hover level comes from a cached `ddcutil getvcp` read of
  the panel, refreshed on hover, selection and after each write. When that
  read cannot happen, for example without ddcutil, the tooltip says the level
  is not exposed instead of inventing a number. An empty list hides the icon,
  and hot-plug is re-checked on every interaction, so connecting or removing
  a monitor needs no bar restart.
- Labels come from the ddcutil model string. Monitors whose name lacks the
  `manufacturer:model` colon form are shown with their raw name.
- Monitors that ignore brightness writes cannot be detected from software:
  the host reports success for them, as on an Acer XB271HU whose firmware
  drops every VCP 10 set. The click menu is the workaround, pointing the
  widget at a monitor that responds.
- When a monitor does not react to scroll, check its own menu for a DDC/CI
  toggle or a picture feature that owns brightness, try a firmware update,
  and isolate the layer with `ddcutil setvcp 10 50 --bus N` from a terminal.
  Writes that genuinely fail, for lack of permission or an offline bus, are
  logged by the widget and visible in the Settings Plugins page.

## Install

One command from a clone of the widget repo:

```sh
./install.sh --layout --with-ddc
```

That copies the plugin into `~/.local/share/otter-shell/plugins/`, adds it to
`layout_left` if it is not in the bar config yet, and runs the one-time DDC
setup below. Restart the bar, or use Reload on the Settings Plugins page.

Prefer to do it by hand? Copy the folder into `~/.local/share/otter-shell/plugins/`,
add `plugin:brightness-widget-desktop` to a layout entry in
`~/.config/otter-shell/otter-bar.conf`, and restart the bar. Plugins are
enabled by default and the manifest's `brightness` and `spawn` capabilities
are granted by default, so no policy edits are needed.

## Troubleshooting

**ddcutil detect works but the bar sees no displays.** otter-bar 0.13.79
enumerates with `ddcutil detect --brief --maxtries 1`, and ddcutil 2.2.x
rejects the single-value `--maxtries` flag, exiting 1 with empty output. Run
`./setup-ddc.sh`, which installs the bundled compat wrapper as
`/usr/local/bin/ddcutil`, or update otter-shell if your distro ships a build
with the flag fixed.

**The icon never appears.** The widget measures zero width and hides itself
until a backlight or a DDC/CI display exists. On a desktop without either,
that is expected.

**A scroll tick can move about twice as much as it should.** In live testing
on otter-bar 0.13.79 with ddcutil 2.2.7, one `adjust_ddc` call with a delta of
-15 moved the panel by -30: the write path applied the delta twice, most
likely a retry loop that recomputes from the current value after the first
write. If ticks feel coarse on your machine, treat the effective step as
double the configured 5%.

**The panel never moves even though the write reports success.** Some
monitors ignore VCP 10 brightness writes at the firmware level; the Acer
XB271HU over DisplayPort does. It answers reads, advertises feature 0x10
and the VCP Set opcode, yet the value never changes, not even for a write
that skips verification, so no tooling or wrapper can force it. Check the
monitor's own menu for a DDC/CI toggle or a picture feature that takes
over brightness, or try a firmware update; otherwise drive that monitor
from its buttons and let the widget handle the ones that respond. The host
still returns success for ignored writes, so this is a monitor limitation
rather than anything the widget can fix.

## DDC/CI permissions on desktops

`setup-ddc.sh` is the only machine-level step. The ddcutil udev rule gives
`/dev/i2c-*` to `root:i2c`, which silently empties the display list for
ordinary users. The script writes a udev rule handing the buses to the video
group, the same pattern the stock brightness rule uses for backlights, reloads
udev and retriggers the buses. It asks for sudo once and prints `ddcutil
detect` afterwards so you can see the monitors appear.