#!/bin/sh
# Grant i2c bus access for DDC/CI, once per machine.
#
# The ddcutil udev rule hands /dev/i2c-* to root:i2c, which leaves ordinary
# desktop users with EACCES and an empty display list. This writes a rule that
# hands the buses to the video group instead, the same pattern the stock
# brightness udev rule uses for backlights and LEDs, so no re-login is needed
# for users already in video (the normal case on a desktop session).
set -e

rule=/etc/udev/rules.d/99-i2c-ddc.rules
line='ACTION=="add", SUBSYSTEM=="i2c-dev", KERNEL=="i2c-[0-9]*", GROUP="video", MODE="0660"'

if ! id -nG | tr ' ' '\n' | grep -qx video; then
  echo "this user is not in the video group; add it first (sudo usermod -aG video \$USER)" >&2
  exit 1
fi

if [ ! -f "$rule" ] || ! grep -q "i2c-dev" "$rule"; then
  sudo sh -c "printf '%s\n' '$line' > '$rule'"
  echo "wrote $rule"
  sudo udevadm control --reload
fi
sudo udevadm trigger --subsystem-match=i2c-dev
echo "i2c buses retriggered; DDC/CI displays should now enumerate."

if command -v ddcutil >/dev/null 2>&1; then
  ddcutil detect 2>&1 | head -8
fi