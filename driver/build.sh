#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
# Compile the HID-BPF driver. Needs: clang bpftool libbpf-devel git (see scripts/00-packages.sh). Run as normal user.
# Headers come from upstream udev-hid-bpf at the tag that matches the installed loader (see: udev-hid-bpf --version).
set -eu
cd "$(dirname "$0")"
TAG=${UHB_TAG:-2.2.0-20251121}
[ -d ext ] || git clone -q --depth 1 --branch "$TAG" https://gitlab.freedesktop.org/libevdev/udev-hid-bpf.git ext
mkdir -p build
for f in src/*.bpf.c; do
	o=build/$(basename "$f" .c).o
	clang -std=gnu11 -fno-stack-protector -O2 -target bpf -g -c -fms-extensions -Wno-microsoft-anon-tag -Wall \
		-I ext/src/bpf "$f" -o "$o.tmp"
	bpftool gen object "$o" "$o.tmp"; rm "$o.tmp"; echo "ok: $o"
done
