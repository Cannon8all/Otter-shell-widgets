#!/bin/bash

# Cycle to the next animation preset. Linking and the OSD live in
# niri-anim-set.sh, so the cycle button and the bar widget menu announce
# exactly alike.

ANIM_DIR="$HOME/.config/niri/animations"
CURRENT_LINK="$ANIM_DIR/current_animation.kdl"

# 1. Get all .kdl files (excluding the symlink itself)
mapfile -t FILES < <(ls "$ANIM_DIR"/*.kdl | grep -v "current_animation.kdl" | sort)

# Check if the directory is empty
if [ ${#FILES[@]} -eq 0 ]; then
    if command -v notify-send >/dev/null 2>&1; then
        notify-send "Niri Error" "No animation files found in $ANIM_DIR"
    else
        otter-osd message "Niri Error: no animation files in $ANIM_DIR"
    fi
    exit 1
fi

# 2. Identify the currently active animation
CURRENT_TARGET=$(readlink -f "$CURRENT_LINK")

NEXT_INDEX=0
for i in "${!FILES[@]}"; do
   if [[ "${FILES[$i]}" == "$CURRENT_TARGET" ]]; then
       # Calculate the next index (loop back to 0 at the end)
       NEXT_INDEX=$(( (i + 1) % ${#FILES[@]} ))
       break
   fi
done

# 3. Hand the next name to the set script; it links and announces.
exec "$HOME/.local/bin/niri-anim-set.sh" "$(basename "${FILES[$NEXT_INDEX]}" .kdl)"