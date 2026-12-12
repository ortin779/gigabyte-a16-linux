#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
# GNOME shortcuts for the Fn keys (run as your normal user, idempotent).
#   Fn+F4  -> KEY_MICMUTE      handled natively by GNOME (nothing to set)
#   Fn+F4  -> KEY_MICMUTE      handled natively by GNOME (nothing to set)
#   Fn+F8  -> Super+P          handled natively by GNOME (display switch); the driver passes it through
#   Fn+F7  -> F17 (XF86Launch8) cycle power profile
#   Fn+F9  -> F18 (XF86Launch9) toggle touchpad (GNOME's built-in Ctrl+Super+F24 binding did not fire)
#   Fn+F10 -> F14 (XF86Launch5) airplane mode
# NOTE: GNOME matches shortcuts by keysym, and the xkb map turns F14/F17/F18 into XF86Launch5/8/9
# (see /usr/share/X11/xkb/symbols/inet), so those names are used below. Do NOT use F13 (XF86Tools): gsd
# permanently binds it to "open Settings".
set -eu
python3 -I - "$HOME" <<'PY'
import subprocess, sys, ast
home = sys.argv[1]
def g(*a): return subprocess.run(['gsettings', *a], check=True, capture_output=True, text=True).stdout.strip()
# display switch: keep Super+P / XF86Display, add F13
cur = ast.literal_eval(g('get', 'org.gnome.mutter.keybindings', 'switch-monitor'))
cur = [k for k in cur if k not in ('F13', 'XF86Tools')]   # earlier, wrong choices
g('set', 'org.gnome.mutter.keybindings', 'switch-monitor', str(cur))
base = '/org/gnome/settings-daemon/plugins/media-keys/custom-keybindings/'
items = [('a16-power', 'A16 power profile', f'{home}/.local/bin/a16-power-profile', 'XF86Launch8'),
         ('a16-airplane', 'A16 airplane mode', f'{home}/.local/bin/a16-airplane-mode', 'XF86Launch5'),
         ('a16-touchpad', 'A16 touchpad toggle', f'{home}/.local/bin/a16-touchpad', 'XF86Launch9')]
schema = 'org.gnome.settings-daemon.plugins.media-keys'
paths = ast.literal_eval(g('get', schema, 'custom-keybindings').replace('@as ', ''))
for ident, name, cmd, key in items:
    p = f'{base}{ident}/'
    if p not in paths: paths.append(p)
    s = f'{schema}.custom-keybinding:{p}'
    g('set', s, 'name', name); g('set', s, 'command', cmd); g('set', s, 'binding', key)
g('set', schema, 'custom-keybindings', str(paths))
print('shortcuts set')
PY
