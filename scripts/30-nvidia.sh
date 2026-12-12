#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
# NVIDIA RTX 5060 driver from RPM Fusion (open kernel module, needed for RTX 50). Run with sudo.
# STATUS: NOT YET RUN on this machine (as of 2026-12-12). Requires RPM Fusion nonfree enabled; Secure Boot was off.
set -eu
[ "$(id -u)" = 0 ] || { echo "run with sudo"; exit 1; }
dnf install -y akmod-nvidia xorg-x11-drv-nvidia-cuda xorg-x11-drv-nvidia-power
echo "== building kernel module for $(uname -r) (a few minutes)"
akmods --force --kernels "$(uname -r)"
ver=$(modinfo -F version nvidia 2>/dev/null || true); [ -n "$ver" ] || { echo "module did not build: see /var/cache/akmods/nvidia/*.log"; exit 1; }
lic=$(modinfo -F license nvidia 2>/dev/null || true); echo "nvidia $ver license=$lic"
if [ "$lic" != "Dual MIT/GPL" ]; then
	echo "proprietary module built; RTX 50 needs the open one -> akmod-nvidia-open"
	dnf swap -y akmod-nvidia akmod-nvidia-open; akmods --force --kernels "$(uname -r)"
fi
for s in nvidia-suspend nvidia-resume nvidia-hibernate nvidia-powerd; do
	systemctl list-unit-files "$s.service" >/dev/null 2>&1 && systemctl enable "$s.service" || true
done
echo "Reboot, then check: nvidia-smi"
