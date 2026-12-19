#!/bin/bash

# Set one animation preset by name and announce it.
# Usage: niri-anim-set.sh <preset>   (the .kdl suffix is optional)
# The toggle script delegates here, so every entry point links the same
# way and shows the same OSD.

ANIM_DIR="$HOME/.config/niri/animations"
CURRENT_LINK="$ANIM_DIR/current_animation.kdl"

announce() {
    if command -v notify-send >/dev/null 2>&1; then
        notify-send -a "Niri Switcher" -r 101 "Niri Visuals" "$1" \
            -i "video-display" -t 1500
    else
        # No notify-send on this box; otter-osd is the OSD channel.
        otter-osd message "Niri Visuals: $1"
    fi
}

NAME="${1%.kdl}"
if [ -z "$NAME" ]; then
    announce "Usage: niri-anim-set.sh <preset>"
    exit 1
fi
TARGET="$ANIM_DIR/$NAME.kdl"
if [ ! -f "$TARGET" ]; then
    announce "No preset named: $NAME"
    exit 1
fi

rm -f "$CURRENT_LINK"
ln -s "$TARGET" "$CURRENT_LINK"

DISPLAY_NAME="${NAME^}"
announce "Now using: $DISPLAY_NAME"