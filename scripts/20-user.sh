#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
# User-level part: helper scripts + GNOME shortcuts. Run WITHOUT sudo.
set -eu
cd "$(dirname "$0")/.."
[ "$(id -u)" != 0 ] || { echo "run as your normal user"; exit 1; }
mkdir -p "$HOME/.local/bin"
install -m755 bin/a16-power-profile bin/a16-airplane-mode bin/a16-touchpad "$HOME/.local/bin/"
sh scripts/shortcuts.sh
