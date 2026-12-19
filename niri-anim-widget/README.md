# niri-anim-widget

A bar widget for otter-shell that switches niri animation presets from
the bar.

The widget draws a single diamond-cluster glyph (U+2756) tinted with
the theme accent, matching the other icons on the bar. Clicking it
opens a menu listing every preset in the animations folder, with the
running preset checked. Picking one re-points `current_animation.kdl`
through `niri-anim-set.sh`, which keeps the on-screen notification the
switcher is known for. Hovering shows the active preset. The list and
the checked row refresh in the background every five seconds, so a
preset changed by the cycle button or a keybind is never stale in the
menu, and the glyph repaints whenever the theme changes.

## Requirements

- An otter-shell bar with plugin support (`plugin:` entries in the
  layout lines of `otter-bar.conf`).
- The niri compositor and an animations folder,
  `~/.config/niri/animations`, holding one `*.kdl` file per preset
  plus a `current_animation.kdl` symlink pointing at the running one.
  The presets ship in `animations/` in this folder and `install.sh`
  copies them there; an existing symlink is left alone, a missing one
  is created from the first preset.
- The switcher scripts in `~/.local/bin`: `niri-anim-set.sh`, which
  links a preset and shows the OSD, and `niri-anim-toggle.sh`, which
  cycles to the next preset for keybinds and buttons. Both ship in
  `scripts/` in this folder and `install.sh` puts them in place.
- The `spawn` and `fs:~/.config/niri/animations` capabilities, which
  `plugin.toml` grants. The widget reads the folder through one shell
  call and watches it for changes, so an idle widget redraws on file
  events rather than a poll. A slow poll stays as the fallback for
  setups where the watch is refused.
- A font with monochrome coverage of U+2756 in the bar font stack,
  such as DejaVu Sans. A color emoji font would draw the glyph untinted
  and it could not follow the theme.
- A theme with an accent colour. The glyph follows it and repaints on
  swap.

## Install

1. Copy the widget folder into the plugins directory:

       cp -r niri-anim-widget ~/.local/share/otter-shell/plugins/

2. Add it to a layout line in `~/.config/otter-shell/otter-bar.conf`,
   for example:

       layout_right = "system_tray,battery,volume,plugin:niri-anim-widget,button_settings"

3. Restart the bar. The first click already has the preset list. If the
   menu says "No animation presets found", check the folder path and
   the scripts described below.

The `install.sh` in this folder does the same copy, installs the two
switcher scripts into `~/.local/bin` and copies the presets in
`animations/` into `~/.config/niri/animations`, creating the
`current_animation.kdl` link only when the folder has none. It never
edits the bar conf; it only reports whether the layout line already
lists the widget. Set `NIRI_ANIM_DIR` to place the presets somewhere
other than the default folder.

## Paths

The animations folder and the set script are constants at the top of
`init.lua`, `ANIM_DIR` and `SET_SCRIPT`. Change them there if your
presets live elsewhere or your scripts sit in another directory.

## Menu behaviour

- Every `*.kdl` file in the animations folder becomes a menu row with
  a pretty name, dashes and underscores turned into spaces.
- The running preset carries the check mark.
- Selecting a row runs `niri-anim-set.sh <name>` and closes the menu.
  The check moves on the next refresh even if the menu closed first.
- The tooltip reads "Niri animation: <preset>".