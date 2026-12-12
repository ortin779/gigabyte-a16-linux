#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
# System-level part (needs root): backlight kernel arg, hwdb rule, HID-BPF driver. Idempotent.
# Run `driver/build.sh` first (as a normal user), then:  sudo scripts/10-system.sh
set -eu
[ "$(id -u)" = 0 ] || { echo "run with sudo"; exit 1; }
cd "$(dirname "$0")/.."
OBJ=driver/build/0010-Gigabyte__Gaming-A16-8104.bpf.o
[ -f "$OBJ" ] || { echo "build the driver first: driver/build.sh"; exit 1; }

echo "== 1. screen brightness: use the amdgpu backlight (acpi_video0 is dead on this laptop)"
if grubby --info=DEFAULT | grep -q 'acpi_backlight=native'; then echo "already set"
else grubby --update-kernel=ALL --args="acpi_backlight=native"; echo "added (reboot needed)"; fi

echo "== 2. hwdb rule: ignore the Fn key's bogus F20"
install -m644 hwdb/61-gigabyte-a16-fn.hwdb /etc/udev/hwdb.d/61-gigabyte-a16-fn.hwdb
systemd-hwdb update; udevadm trigger --subsystem-match=input --action=change

echo "== 3. HID-BPF driver (Fn key fix)"
udev-hid-bpf install --force "$OBJ"
udevadm control --reload
for d in /sys/bus/hid/devices/0003:0414:8104.*; do
	[ -e "$d" ] && udev-hid-bpf add --replace "$d" /etc/udev-hid-bpf/0010-Gigabyte__Gaming-A16-8104.bpf.o >/dev/null 2>&1 || true
done
echo "done. Verify with: sudo evtest  (Fn alone sends nothing; Fn+F4 sends KEY_MICMUTE)"
