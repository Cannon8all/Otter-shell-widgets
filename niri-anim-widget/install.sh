#!/bin/bash
# Install this widget and its two switcher scripts into a live bar
# setup. Safe to run again: identical files copy over unchanged and
# the bar conf is never edited, only checked.

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PLUGIN_DIR="${OTTER_PLUGIN_DIR:-$HOME/.local/share/otter-shell/plugins}"
BIN_DIR="$HOME/.local/bin"
CONF="$HOME/.config/otter-shell/otter-bar.conf"

mkdir -p "$PLUGIN_DIR/niri-anim-widget"
cp "$ROOT/init.lua" "$ROOT/plugin.toml" "$ROOT/README.md" \
    "$PLUGIN_DIR/niri-anim-widget/"
echo "installed widget: niri-anim-widget"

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