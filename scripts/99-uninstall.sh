#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
# Undo everything 10-system.sh and 20-user.sh did. Run with sudo (user parts are removed for $SUDO_USER).
set -eu
[ "$(id -u)" = 0 ] || { echo "run with sudo"; exit 1; }
for d in /sys/bus/hid/devices/0003:0414:8104.*; do [ -e "$d" ] && udev-hid-bpf remove "$d" >/dev/null 2>&1 || true; done
rm -f /etc/udev-hid-bpf/0010-Gigabyte__Gaming-A16-8104.bpf.o /etc/udev/rules.d/99-hid-bpf-0010-Gigabyte__Gaming-A16-8104.rules
rm -f /etc/udev/hwdb.d/61-gigabyte-a16-fn.hwdb
systemd-hwdb update; udevadm control --reload; udevadm trigger --subsystem-match=input --action=change
grubby --update-kernel=ALL --remove-args="acpi_backlight=native" || true
echo "System parts removed (reboot to fully restore brightness behaviour)."
echo "Per-user parts: rm ~/.local/bin/a16-*; remove 'A16 ...' custom shortcuts in Settings > Keyboard; remove F13 from display switching if you want."
