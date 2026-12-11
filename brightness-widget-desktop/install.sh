#!/bin/sh
# Install brightness-widget-desktop for the current user.
#
#   ./install.sh              copy the plugin into ~/.local/share/otter-shell/plugins
#   ./install.sh --layout     also add it to layout_left if it is not there yet
#   ./install.sh --with-ddc   also run setup-ddc.sh afterwards
set -e

src=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
dst="$HOME/.local/share/otter-shell/plugins/brightness-widget-desktop"
conf="$HOME/.config/otter-shell/otter-bar.conf"

mkdir -p "$dst"
cp "$src/init.lua" "$src/plugin.toml" "$src/README.md" "$dst/"
echo "installed to $dst"

case " $* " in
  *" --layout "*)
    if [ -f "$conf" ] && ! grep -q "brightness-widget-desktop" "$conf"; then
      sed -i 's|^layout_left = "\([^"]*\)"|layout_left = "plugin:brightness-widget-desktop,\1"|' "$conf"
      echo "added to layout_left in $conf"
    else
      echo "layout already mentions the widget, left alone"
    fi
    ;;
esac

case " $* " in
  *" --with-ddc "*) sh "$src/setup-ddc.sh" ;;
esac

echo
echo "restart the bar (or use Reload on the Settings Plugins page) to pick it up."