#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
# Packages needed to build/inspect the keyboard driver. Run with sudo.
set -eu
dnf install -y clang bpftool libbpf-devel udev-hid-bpf git evtest
