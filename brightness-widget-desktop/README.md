# Brightness widget for desktop monitors

A bar widget that shows and adjusts screen brightness on machines without a
panel backlight, such as a desktop driving external monitors. The stock
brightness widget reads the sysfs backlight and hides itself when there is
none; this one falls back to DDC/CI, the control channel built into most
external monitors, so desktops stay adjustable from the bar.

## Quick start

1. Install `ddcutil` if it is not already present. The widget reads and
   writes monitor brightness through it, and without it DDC/CI monitors
   never appear:

   ```sh
   sudo apt install ddcutil    # Debian and Ubuntu
   sudo dnf install ddcutil    # Fedora
   sudo pacman -S ddcutil      # Arch
   ```

2. Run the installer from a clone of this repo:

   ```sh
   ./install.sh --layout --with-ddc
   ```

   It copies the plugin into place, adds it to the bar layout and runs the
   one-time DDC/CI setup. It asks for your sudo password once.

3. Restart the bar, or use Reload on the Settings Plugins page.

4. Scroll on the sun icon in the bar to change brightness. Hover it to see
   the current level and which monitor it controls.

If the icon appears, you are done. If not, jump to
[Troubleshooting](#troubleshooting).

## Install in detail

### Option A: the installer script (recommended)

`./install.sh --layout --with-ddc` needs `ddcutil` already installed (step 1
of the quick start) and then does three things:

- Copies the plugin folder into `~/.local/share/otter-shell/plugins/`.
- Adds `plugin:brightness-widget-desktop` to `layout_left` in
  `~/.config/otter-shell/otter-bar.conf` if it is not there yet.
- Runs `./setup-ddc.sh`, the one-time machine setup described below.

Restart the bar afterwards, or use Reload on the Settings Plugins page.

### Option B: by hand

1. Install `ddcutil` with your distro's package manager, as in the quick
   start above.
2. Copy this folder into `~/.local/share/otter-shell/plugins/`.
3. Open `~/.config/otter-shell/otter-bar.conf` and add
   `plugin:brightness-widget-desktop` to whichever layout entry you want it
   in, for example `layout_left = "plugin:brightness-widget-desktop,..."`.
4. Run `./setup-ddc.sh` once, or do its two steps by hand: a udev rule
   handing `/dev/i2c-*` to the `video` group, and the compat wrapper from
   Troubleshooting if your ddcutil is 2.2.x.
5. Restart the bar, or use Reload on the Settings Plugins page.

No policy edits are needed. Plugins are enabled by default, and the
`brightness` and `spawn` capabilities in the manifest are granted by default.

### The one-time DDC/CI setup

Run `./setup-ddc.sh` once per machine if you drive monitors over DDC/CI. It
asks for sudo once and does two things:

- Writes a udev rule that hands the `/dev/i2c-*` buses to the `video` group.
  The stock ddcutil rule gives them to `root:i2c`, which silently empties the
  display list for ordinary users.
- Installs a small compatibility wrapper as `/usr/local/bin/ddcutil` when a
  newer one is missing, working around a flag bug in ddcutil 2.2.x (see
  Troubleshooting).

It prints `ddcutil detect` at the end so you can see your monitors appear.

## Using the widget

- **Hover** the icon to see the current level and its source, for example
  `Brightness: 62%` with `via DDC/CI DP-1` or `via backlight`. On DDC/CI
  monitors the level is read from the panel itself and cached for a few
  seconds, so the number is the panel's real value. With no source available
  the tooltip says so instead of guessing.
- **Scroll up or down** to change brightness by 5% per tick. A short debounce
  keeps a fast flick from jumping several ticks at once.
- **Left click** opens a menu listing the detected monitors, with a radio
  marker on the one the widget drives. Pick an entry to switch the target.
  This matters because some monitors ignore brightness writes entirely. The
  hover adds a "click to choose monitor" hint when there is a choice.
- **Left click on a laptop or any machine with a real backlight** opens the
  bar's brightness slider instead, exactly like the stock widget.
- **Hot-plug works.** Sources are re-checked on every interaction, so
  connecting or removing a monitor needs no bar restart.

## Requirements

- otter-shell with Lua widget support.
- For external monitors: DDC/CI enabled on the monitor, the cable and the
  display port, plus `ddcutil` installed on the system.
- Nothing else. No backlight is needed, and that is the whole point.

## Troubleshooting

**The icon never appears.** The widget hides itself until a backlight or a
DDC/CI display exists. On a desktop without either, that is expected. If you
expect a monitor to show up, run `ddcutil detect` in a terminal: if it lists
your monitors but the bar sees none, use the setup script or the wrapper fix
below.

**`ddcutil detect` works but the bar sees no displays.** otter-bar 0.13.79
enumerates with `ddcutil detect --brief --maxtries 1`, and ddcutil 2.2.x
rejects the single-value `--maxtries` flag, exiting 1 with empty output. Run
`./setup-ddc.sh`, which installs the bundled compat wrapper as
`/usr/local/bin/ddcutil`, or update otter-shell if your distro ships a build
with the flag fixed.

**A scroll tick moves about twice as much as it should.** In live testing on
otter-bar 0.13.79 with ddcutil 2.2.7, one write with a delta of -15 moved the
panel by -30: the write path applied the delta twice, most likely a retry
loop that recomputes from the current value after the first write. If ticks
feel coarse on your machine, treat the effective step as double the
configured 5%.

**The panel never moves even though the write reports success.** Some
monitors ignore VCP 10 brightness writes at the firmware level. They answer
reads and advertise the brightness feature, yet the value never changes, not
even for a write that skips verification, so no tooling can force it. Check
the monitor's own menu for a
DDC/CI toggle or a picture feature that takes over brightness, or try a
firmware update. Otherwise drive that monitor from its buttons and let the
widget handle the ones that respond. Use the click menu to point the widget
at a responsive monitor.

**The tooltip says the level is not exposed.** The read of the panel's own
value failed, usually because ddcutil is missing or the bus is offline. The
widget still adjusts brightness; only the displayed number is missing.

**Where to look when something fails.** Writes that genuinely fail, for lack
of permission or a dead bus, are logged by the widget. Open Settings, the
Plugins page, and read the recent log lines for
`brightness-widget-desktop`.

## Monitor compatibility notes

- The widget adapts to whatever the host reports. An empty display list hides
  the icon; a display with no readable level yields the "not exposed" tooltip
  instead of an invented number.
- Labels come from the ddcutil model string. Monitors whose name lacks the
  `manufacturer:model` colon form are shown with their raw name.
- Monitors that ignore brightness writes cannot be detected from software:
  the host reports success for them. The click menu is the workaround.