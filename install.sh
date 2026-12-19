#!/bin/bash
# Install every widget in this repo into the otter-shell plugins
# directory, put the niri switcher scripts in ~/.local/bin, and add
# missing plugin entries to layout_right in otter-bar.conf. Safe to
# run again: identical files copy over unchanged and layout entries
# that already exist are left alone.

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PLUGIN_DIR="${OTTER_PLUGIN_DIR:-$HOME/.local/share/otter-shell/plugins}"
BIN_DIR="$HOME/.local/bin"
CONF="$HOME/.config/otter-shell/otter-bar.conf"

WIDGETS=(
    cpu-power-widget
    live-network-widget
    niri-anim-widget
    system-monitor-combo-widget
)

mkdir -p "$PLUGIN_DIR"
for w in "${WIDGETS[@]}"; do
    if [ ! -d "$ROOT/$w" ]; then
        echo "error: $w is missing from the repo" >&2
        exit 1
    fi
    mkdir -p "$PLUGIN_DIR/$w"
    cp "$ROOT/$w/init.lua" "$ROOT/$w/plugin.toml" "$PLUGIN_DIR/$w/"
    if [ -f "$ROOT/$w/README.md" ]; then
        cp "$ROOT/$w/README.md" "$PLUGIN_DIR/$w/"
    fi
    echo "installed widget: $w"
done

# The niri animation widget shells out to these two scripts; the menu
# and the cycle keybind both end up in niri-anim-set.sh.
mkdir -p "$BIN_DIR"
for s in niri-anim-set.sh niri-anim-toggle.sh; do
    install -m 0755 "$ROOT/niri-anim-widget/scripts/$s" "$BIN_DIR/$s"
    echo "installed script: $s"
done

# Report which widgets the bar conf does not show yet. Placement is a
# layout decision, so the script never edits the conf; it only says
# what is missing and where to put it.
if [ -f "$CONF" ]; then
    missing=()
    for w in "${WIDGETS[@]}"; do
        grep -q "plugin:$w" "$CONF" || missing+=("$w")
    done
    if [ ${#missing[@]} -eq 0 ]; then
        echo "layout already lists every widget"
    else
        echo "note: not in any layout yet: ${missing[*]}"
        echo "      add plugin:<name> to a layout line in $CONF to show them"
    fi
else
    echo "note: $CONF not found; add the plugins to a layout line by hand" >&2
fi

echo
echo "Done. Restart the bar to pick the widgets up:"
echo "  pkill -x otter-bar && otter-bar &"