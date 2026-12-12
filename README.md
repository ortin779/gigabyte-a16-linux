# Gigabyte GAMING A16 3VH on Fedora Linux: hardware fixes

Fixes and a restore kit for a **Gigabyte GAMING A16 3VH** (Ryzen 7 260 + Radeon 780M, RTX 5060 Max-Q, BIOS FB0C)
running **Fedora 45 / GNOME 51 (Wayland), kernel 7.3**. Secure Boot was off. Written 2026-12-12.
Gigabyte's GiMATE / Control Center are Windows-only; this repo replaces what can be replaced.

## Status

| # | Problem | Status | Fix |
|---|---|---|---|
| 1 | Screen brightness keys + Quick Settings slider did nothing | **fixed** | kernel arg `acpi_backlight=native` |
| 2 | Fn key alone toggled the microphone | **fixed** | HID-BPF driver (+ hwdb rule as fallback) |
| 3 | Fn+F4 (mic mute) / Fn+F7 / Fn+F10 had no working function | **fixed** | same driver + GNOME shortcuts |
| 4 | RTX 5060 running on `nouveau` | **installed 2026-12-12**, verify after reboot | `scripts/30-nvidia.sh` (RPM Fusion `akmod-nvidia` 620.85.02, open kernel module) |
| 5 | Keyboard backlight brightness/colour from Linux | **on/off only (decided to stop)** | Fn+Space on/off works (firmware). The WMI `KBLL` control turned out to be an on/off switch, no brightness steps; colours would need a USB capture from Windows. Details: [`docs/firmware-wmi.md`](docs/firmware-wmi.md) |
| 6 | Fan control | **not pursued** | no Linux driver; the firmware WMI interface does expose fan RPM/duty ([`docs/firmware-wmi.md`](docs/firmware-wmi.md)). Fn+F7 cycles power profiles instead |
| 7 | GPU mux (iGPU / dGPU-only display mode) | **no OS control found** | not in the WMI interface; likely a BIOS setting (see the doc) |

## Restore everything (fresh install or after a problem)

```sh
git clone <this repo> && cd gigabyte-a16-linux
sudo scripts/00-packages.sh      # clang bpftool libbpf-devel udev-hid-bpf git evtest
driver/build.sh                  # as normal user: compiles the Fn-key driver
sudo scripts/10-system.sh        # backlight arg + hwdb rule + driver install (idempotent)
scripts/20-user.sh               # as normal user: helper scripts + GNOME shortcuts
sudo reboot
# optional, NVIDIA: sudo scripts/30-nvidia.sh && reboot
```

Undo system changes: `sudo scripts/99-uninstall.sh`. If the laptop keyboard ever misbehaves, use an external
keyboard (or a TTY) and run that script; nothing here touches firmware or the bootloader beyond one kernel argument.

## 1. Brightness: `acpi_backlight=native`

The kernel registers two backlight controls for the one panel:

| Control | Type | Effect |
|---|---|---|
| `/sys/class/backlight/acpi_video0` | firmware (max 49) | **dead**, but GNOME prefers it, so slider and keys did nothing |
| `/sys/class/backlight/amdgpu_bl*` | raw (max 65535) | the real panel control (`amdgpu_bl2` before the NVIDIA driver was installed, `amdgpu_bl1` after: the number just follows GPU enumeration) |

`acpi_backlight=native` removes `acpi_video0`, so GNOME uses the `amdgpu_bl*` device. How it was confirmed: writing to `amdgpu_bl2` (the name at the time)
dimmed/brightened the panel; writing to `acpi_video0` did nothing visible. gsd-power also logged
`backlight_abs_to_percentage: assertion 'max > min' failed` before the fix.
Fallbacks if it ever regresses: `acpi_backlight=nvidia_wmi_ec` (module exists), remove the arg after a BIOS/kernel update
(since 6.1 the default is often right), or set BIOS graphics to Hybrid.

## 2. The Fn key: what the keyboard really sends

The internal keyboard is USB `0414:8104`. The firmware reports **the Fn key itself as `F20`** (HID usage `0x6f`,
scancode `0x7006f`), which GNOME/KDE map to *Microphone Mute*. So any Fn press toggled the mic.
The real mic-mute key (Fn+F4) is only sent as a vendor report that Linux ignores. Captured with `evtest` + raw `hidraw`:

| Combo | Raw message | Before | With the driver |
|---|---|---|---|
| Fn alone | key array `6f` (F20) | mic toggle | nothing |
| Fn+F1 / F2 / F3 | consumer `e2` / `ea` / `e9` | mute / vol- / vol+ | unchanged |
| Fn+F4 | vendor `04 00 00 92` (+ F20) | nothing (mic mute lost) | `KEY_MICMUTE` |
| Fn+F5 / F6 | consumer `70` / `6f` | brightness -/+ | unchanged |
| Fn+F7 (fan icon) | vendor `04 00 00 84` | nothing | `F17` |
| Fn+F8 (display) | Meta+P typed by firmware | Super+P | unchanged: passes through, GNOME's native Super+P display switch handles it |
| Fn+F9 (touchpad lock) | vendor `04 00 00 81` + Ctrl+Meta+F24 typed by firmware | nothing (GNOME's built-in Ctrl+Super+F24 binding never fired) | typed macro dropped, sends `F18` (XF86Launch9) -> `bin/a16-touchpad` |
| Fn+F10 (airplane) | radio report `07 01` | `KEY_RFKILL` | `F14` |
| Fn+F11 / F12 | Meta+Shift+S / Meta+H typed by firmware | same | unchanged |
| Fn+Space | firmware toggles the keyboard light; vendor `04 01 18 00` (*per upstream notes, not captured here*) | works | unchanged (not touched) |
| Fn+Esc | firmware Fn-lock, vendor `04 00 01 95` (*per upstream notes, not tested here*) | n/a | unchanged |

Plain F1-F12 are ordinary function keys on this keyboard (media functions need Fn).

### The driver (`driver/`)

A small **HID-BPF** program (runs in the kernel, verified by the BPF verifier, no module and no daemon) that drops the
bogus F20 and turns the vendor messages into real keys. It is adapted from
[gustavoguedess/gigabyte-a16-fn-keys](https://github.com/gustavoguedess/gigabyte-a16-fn-keys) (GPL-2.0), which targets the
`0414:8105` keyboard revision. The original is kept as `driver/ORIGINAL-8105-by-gustavoguedess.bpf.c`.
The upstream prebuilt binary was deliberately **not** used; this build is compiled from the reviewed source.

What differs on `8104` (found by parsing `/sys/bus/hid/devices/0003:0414:8104.*/report_descriptor`):

| | upstream 8105 | this laptop 8104 |
|---|---|---|
| keyboard descriptor | 77 bytes, report ID 1 | **75 bytes, no report ID** |
| keyboard report | 37 bytes, array at 3..8, bitmap at 9 | **36 bytes, array at 2..7, bitmap at 8** |
| consumer/vendor descriptor | 202 bytes | **226 bytes** |
| vendor ID 4 (4 bytes), radio ID 7 (2 bytes), free ID 0x10 | same | same |

Run `diff -u driver/ORIGINAL-8105-by-gustavoguedess.bpf.c driver/src/0010-Gigabyte__Gaming-A16-8104.bpf.c` to see the whole change.
Interfaces `.0001` (keyboard) and `.0003` (consumer/vendor) get the program; `.0002/.0004/.0005` correctly refuse it
(`probe()` rejects their descriptor sizes), and `udev-hid-bpf` prints a harmless warning for those.

Installed files: `/etc/udev-hid-bpf/0010-Gigabyte__Gaming-A16-8104.bpf.o` and
`/etc/udev/rules.d/99-hid-bpf-0010-Gigabyte__Gaming-A16-8104.rules`.
The hwdb rule (`/etc/udev/hwdb.d/61-gigabyte-a16-fn.hwdb`) also drops scancode `7006f` and keeps working without the driver.

### Shortcuts (GNOME, `scripts/shortcuts.sh`)

- **Fn+F4** mic mute, **Fn+F8** display switch (Super+P): native GNOME, nothing to configure.
- **Fn+F7 (F17 = `XF86Launch8`)** runs `bin/a16-power-profile`: cycles power-saver / balanced / performance via the tuned-ppd D-Bus API.
- **Fn+F9 (F18 = `XF86Launch9`)** runs `bin/a16-touchpad` (toggles `org.gnome.desktop.peripherals.touchpad send-events`).
  The firmware sends the Fn+F9 vendor report **twice, ~0.1 s apart, per press**, so the script ignores a second trigger within 0.4 s
  (without that it toggled off and straight back on: a notification but no effect).
- **Fn+F10 (F14 = `XF86Launch5`)** runs `bin/a16-airplane-mode` (rfkill block/unblock all).
- GNOME matches shortcuts by **keysym**, not key name: the xkb map turns F14/F17/F18 into `XF86Launch5/8/9`.
  Don't use F13 (`XF86Tools`): gsd permanently binds it to "open Settings" (that broke Fn+F8 in the first version).

### Known behaviour

- **Fn+F8 (display switch)** sends Super+P, but GNOME shows its display-switch popup only when 2+ displays are connected.
  With only the built-in panel (`eDP-2`) it does nothing visible. Test it with an external monitor.
- Fn+F9 / touchpad: `send-events disabled` really does disable this ELAN touchpad (verified by hand); `libinput list-devices`
  can't show that setting, it only sees a fresh device.

## After a kernel or BIOS update

- Brightness: check `ls /sys/class/backlight` shows only one `amdgpu_bl*`; if the keys die, see the fallbacks above.
- Driver: HID-BPF objects are CO-RE, so kernel updates should not need a rebuild. If a BIOS update changes the keyboard
  descriptor sizes, `hid_bpf probe()` stops matching and Fn goes back to the old (mic toggling) behaviour: the hwdb rule still stops
  the toggling. Re-read `report_descriptor` sizes and update `KBD_RDESC_SIZE`/`MISC_RDESC_SIZE`/offsets in the source, then `driver/build.sh` + `sudo scripts/10-system.sh`.
- Loader version: `driver/build.sh` fetches headers from the udev-hid-bpf tag in `UHB_TAG` (default `2.2.0-20251121`, matching Fedora 45).
  If `udev-hid-bpf --version` changes a lot, rebuild with the matching tag: `UHB_TAG=<tag> driver/build.sh`.

## Things that did not work / lessons

- GiMATE and Gigabyte Control Center: Windows only. No Linux build exists.
- The keyboard's `HID LampArray` interface (`/dev/hidraw4`) only controls one "notification" lamp, not the RGB keyboard.
  Keyboard light brightness/colour needs Gigabyte's private protocol (would need USB captures from Windows).
- Root scripts that call `gsettings` print `dconf-CRITICAL` noise and read nothing useful; run those as the user.
- `evtest` piped through `stdbuf -oL` printed nothing under `pkexec`; plain `evtest | grep` works.
- `udev-hid-bpf add` loads a driver temporarily (gone on reboot); `udev-hid-bpf install` makes it permanent. Test with `add` first.

## NVIDIA (RTX 5060 Max-Q)

`sudo scripts/30-nvidia.sh` installs RPM Fusion `akmod-nvidia` + CUDA + power-management packages and builds the module.
On 2026-12-12 it built `nvidia 620.85.02` with license `Dual MIT/GPL` (= the open kernel module, required for RTX 50), for kernel 7.3.8.
The packages add `rd.driver.blacklist=nouveau,nova_core modprobe.blacklist=nouveau,nova_core` to the kernel args, and enable
`nvidia-suspend/resume/hibernate/powerd`. The `akmods` service rebuilds the module after kernel updates:
**after a kernel update, wait a few minutes before the first reboot** (`modinfo -F version nvidia` must print a version for the new kernel,
or run `sudo akmods --force`). Secure Boot was off; with Secure Boot on, the module would need a signing key.

Verified after reboot on 2026-12-12: `nvidia-smi` OK (idle P8, ~3 W), `lspci -k` shows `Kernel driver in use: nvidia`, nouveau not loaded,
`runtime_status` = `suspended` when idle (note `nvidia-smi` itself wakes the GPU, so read sysfs when checking),
and `switcherooctl launch -g 1 glxinfo -B` reports the RTX 5060.
To re-check: `nvidia-smi`, `lspci -k | grep -A3 'RTX 5060'`, `cat /sys/bus/pci/devices/0000:01:00.0/power/runtime_status`
(should read `suspended` when idle). Run an app on the dGPU with right-click > "Launch using Discrete Graphics Card" or `switcherooctl launch <app>`.

## License

Licensed under the **GNU General Public License, version 2 only** (`GPL-2.0-only`), the same license as the Linux kernel. See [`LICENSE`](LICENSE).
The HID-BPF driver in `driver/` is a derivative of
[gustavoguedess/gigabyte-a16-fn-keys](https://github.com/gustavoguedess/gigabyte-a16-fn-keys) (GPL-2.0), kept under the same license.
Use at your own risk: these changes were made and tested on one laptop (Gigabyte GAMING A16 3VH, BIOS FB0C).
