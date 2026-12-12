# Firmware control interface (ACPI/WMI) of the Gigabyte GAMING A16 3VH

Found by disassembling the ACPI tables on 2026-12-12 (BIOS FB0C): `sudo cp /sys/firmware/acpi/tables/{DSDT,SSDT*} .` then
`iasl -e SSDT*.bin -d DSDT.bin` (package `acpica-tools`). **Read-only research: nothing here has been written to the firmware.**
Field names below come straight from the ACPI source; what they *mean* is inferred from the names. Verify before relying on them.

## What exists

- ACPI device `\_SB.PCI0.AMW0` (a legacy-style WMI device) declares 4 GUIDs. They are the four WMI devices that already show up in
  `/sys/bus/wmi/devices/` on this laptop, **with no kernel driver bound**:

  | GUID | object | meaning |
  |---|---|---|
  | `ABBC0F6C-8EA1-11D1-00A0-C90629100000` | `AC` | data block (`WQAC`/`WSAC`) |
  | `ABBC0F6F-8EA1-11D1-00A0-C90629100000` | `BC` | method `WMBC`: **read** side |
  | `ABBC0F75-8EA1-11D1-00A0-C90629100000` | `BD` | method `WMBD`: **write** side |
  | `ABBC0F72-8EA1-11D1-00A0-C90629100000` | event `0xD2` | notifications (Fn keys etc.) |

- `WMBD(instance, function_id, value)` and `WMBC(instance, function_id, value)` switch on `function_id` and read/write
  embedded-controller (EC) fields. This is what Gigabyte Control Center / GiMATE use on Windows.
- Also present: Gigabyte device `GBT0005` (`GAPD`), NVIDIA Optimus DSMs (`NVOP`, `NVJT`, `NBCI`, `NVPCF`), AMD PMF (`FanControlMode`/`FanControlIndex`).

## Function ids (EC field names from the ACPI source)

| id | EC field(s) | probable meaning | read (`WMBC`) | write (`WMBD`) |
|---|---|---|---|---|
| `0xF6` | `KBLL` | **keyboard backlight level** | yes | yes |
| `0x46` / `0x47` | `FAN1`,`FDTY` / `FAN2`,`GDTY` | fan 1 / fan 2 target and duty | yes | yes |
| `0x70`, `0x6B`, `0x6F`, `0x7D`, `0x71`, `0x57` | `FAN1/FAN2`, `TFAN`, `GFAN`, `FANB`, `CRAF` | fan mode / curve / boost | yes | yes |
| `0xE4` / `0xE5` | `RPM1` / `RPM2` | fan RPM | yes | no |
| `0xE1`, `0xE2`, `0xE3` | `CTMP`, `SKTC` | CPU / skin temperatures | yes | no |
| `0x80` | `PL3E` | power limit (PL3) enable | yes | yes |
| `0x87` / `0x88` | `PLED` / `BLED` | LEDs | yes | yes |
| `0xC4` | `LCDO` | LCD on/off | yes | yes |
| `0xC7`, `0xC9`, `0xCA`, `0xCB` | `MUTE`, `FNKS`, `PSON`, `WINK` | mic/speaker mute, Fn-key state, power-on, Windows-key lock | yes | yes |
| `0xEF` | `LIDF` | lid flag | yes | no |

## GPU mux

**No mux / GPU-mode control exists in this interface.** The only mention is the string `DisplayMux` in SSDT14 (AMD platform firmware):
`\_OSI("DisplayMux")` tells the firmware the OS understands display muxes. `/sys/class/drm` shows the panel (`eDP-2`) on the
AMD iGPU and the NVIDIA GPU's `eDP-1` disconnected, i.e. the mux currently routes the panel through the iGPU (hybrid). Switching it is
therefore most likely a **BIOS setup option** (or done by Windows tooling through something other than this WMI interface). Check the BIOS menus.
`envycontrol` / `supergfxctl` only change *driver-level* modes (hybrid / integrated / NVIDIA-only), not a hardware mux.

## What this makes possible (not done)

1. **Keyboard backlight levels in GNOME's slider**: a small out-of-tree kernel module that calls `wmi_evaluate_method()` on
   `ABBC0F75-…` with function `0xF6` and registers `/sys/class/leds/…::kbd_backlight`. Level range and colour control still unknown.
2. **Fan RPM/temperature readout** (`0xE4/0xE5`, `0xE1/0xE2`) as a `hwmon` device: read-only and low risk.
3. **Fan control / power limits** (`0x46/0x47/0x70/0x80`): possible, but wrong writes can overheat the machine. Only after reading
   the existing values and understanding the ranges.

Quick prototyping needs an ACPI call tool (e.g. the out-of-tree `acpi_call` module) calling `\_SB.PCI0.AMW0.WMBC`/`WMBD`. Start with reads.

## Prototype: read-only probe module (`kernel/gigabyte-wmi-probe/`)

A tiny kernel module that binds to the read-side WMI object (`ABBC0F6F-…`, ACPI method `WMBC`) and exposes
`/sys/bus/wmi/devices/ABBC0F6F-8EA1-11D1-00A0-C90629100000-1/fn` (root only). It accepts only an allowlist of
function ids that are pure `Return (<EC field>)` reads in the DSDT (`0xF6 0xE1 0xE2 0xE3 0xE4 0xE5 0xEF`) and rejects everything else with `EPERM`.
Build/test (needs `kernel-devel` for the running kernel, Secure Boot off or a signed module):

```sh
cd kernel/gigabyte-wmi-probe && make
sudo insmod gigabyte_wmi_probe.ko
echo 0xF6 | sudo tee /sys/bus/wmi/devices/ABBC0F6F-*/fn && sudo cat /sys/bus/wmi/devices/ABBC0F6F-*/fn
sudo rmmod gigabyte_wmi_probe
```

Results on 2026-12-12 (idle, lid open): `0xF6` KBLL = 0, `0xE1` = 26 (CPU/EC temperature, °C), `0xE2/0xE3` = 0, `0xE4/0xE5` fan RPM = 0 (fans stopped), `0xEF` = all ones.
Calls into non-allowlisted ids (`0x80 0x70 0x46 0xFA 0x03`) were refused by the module. Do **not** call `0x03` (fires a notification) or `0xE6` (touches an I/O port).
Open question: whether `KBLL` follows the light changed with Fn+Space (firmware) or is only the last level written by the OS.

### Write experiment (`kernel/gigabyte-wmi-kbl-test/`)

Separate module bound to the write-side object (`ABBC0F75-…`, `WMBD`). Only function `0xF6`, only values 0..3, root-only `kbl` file.
`WMBD` has no preamble: case `0xF6` is just `KBLL = Arg2; Return (KBLL)` (EC offset 0x31, one byte).
2026-12-12: writing 1, 2, 3, 0 was accepted and read back identically through the read-side probe (`0xF6`); the original value `0` was restored.
`KBLL` does **not** follow Fn+Space (stays 0 while the firmware toggles the light), so it is an OS-set level, not the live on/off state.
Owner's observation during the 1, 2, 3, 0 sequence: the light turned **on** at level 1, looked the same at 2 and 3, and turned **off** at 0.
Conclusion: `KBLL` behaves as an **on/off switch** (0 = off, non-zero = on) with no visible brightness steps, so it is not a brightness control.
Fn+Space (handled in firmware) already gives on/off, so **no driver was written and none is installed** (the two modules in `kernel/` are experiments only).

### If someone wants brightness levels or colours

- Probably only reachable over the keyboard's own USB vendor channels: HID interfaces 1 and 3 of `0414:8104` (usage pages `0xFF00`/`0xFF01`, 64-byte reports,
  descriptors in `/sys/bus/hid/devices/0003:0414:8104.0002|0004/report_descriptor`). Nothing public was found for this USB ID (OpenRGB, ite8291r3, kernel HID patches).
- The practical route is a USB capture (Wireshark + usbmon / USBPcap) of Gigabyte's Windows software changing brightness/colour, as done for the Aorus 15P
  in [DevPika/aorus-keyboard-rgb](https://github.com/DevPika/aorus-keyboard-rgb). Do not send unknown vendor reports blind.
- Optional small win if ever wanted: a `kbd_backlight` LED class device with `max_brightness 1` backed by `KBLL`, which would let GNOME turn the light off when idle.
