#!/bin/bash
# Install this widget, its two switcher scripts and the animation
# presets into a live bar setup. Safe to run again: identical files
# copy over unchanged, the bar conf is never edited, only checked, and
# the running preset symlink is left alone.

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PLUGIN_DIR="${OTTER_PLUGIN_DIR:-$HOME/.local/share/otter-shell/plugins}"
BIN_DIR="$HOME/.local/bin"
CONF="$HOME/.config/otter-shell/otter-bar.conf"

mkdir -p "$PLUGIN_DIR/niri-anim-widget"
cp "$ROOT/init.lua" "$ROOT/plugin.toml" "$ROOT/README.md" \
    "$PLUGIN_DIR/niri-anim-widget/"
echo "installed widget: niri-anim-widget"

# The animation presets ship with the widget. Copy them into the niri
# config so a fresh machine has the whole menu; the
# current_animation.kdl symlink is never touched when it exists, so
# the running preset survives a reinstall, and is created from the
# first preset only when the folder has no link yet.
ANIM_DIR="${NIRI_ANIM_DIR:-$HOME/.config/niri/animations}"
mkdir -p "$ANIM_DIR"
copied=0
for f in "$ROOT"/animations/*.kdl; do
    cp "$f" "$ANIM_DIR/"
    copied=$((copied + 1))
done
echo "installed $copied animation presets into $ANIM_DIR"
if [ ! -e "$ANIM_DIR/current_animation.kdl" ]; then
    first=$(ls "$ROOT"/animations/*.kdl | sort | head -1)
    first=${first##*/}
    ln -s "$ANIM_DIR/$first" "$ANIM_DIR/current_animation.kdl"
    echo "linked current_animation.kdl to $first"
fi

# The widget shells out to these two scripts; the menu and the cycle
# keybind both end up in niri-anim-set.sh.
mkdir -p "$BIN_DIR"
for s in niri-anim-set.sh niri-anim-toggle.sh; do
    install -m 0755 "$ROOT/scripts/$s" "$BIN_DIR/$s"
    echo "installed script: $s"
done

# Placement is a layout decision, so the script never edits the conf;
# it only says whether the layout already shows the widget.
if [ -f "$CONF" ]; then
    if grep -q "plugin:niri-anim-widget" "$CONF"; then
        echo "layout already lists the widget"
    else
        echo "note: add plugin:niri-anim-widget to a layout line in $CONF to show it"
    fi
else
    echo "note: $CONF not found; add the plugin to a layout line by hand" >&2
fi

echo
echo "Done. Restart the bar to pick the widget up:"
echo "  pkill -x otter-bar && otter-bar &"