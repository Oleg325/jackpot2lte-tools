# Samsung Galaxy A8+ (2018) `jackpot2lte` — mainline Linux port

Device: SM-A730F, Exynos 7885, 4 GB RAM, 32 GB eMMC.
Boot chain: Samsung S-Boot → BOOT (uniLoader, Android boot image v1) → mainline
Linux `Image` + DTB + embedded initramfs → rootfs on `/dev/mmcblk0p25`.

> **AI-assisted project:** much of the bring-up, driver work, build scripts and
> documentation was done with AI assistance; all hardware results were tested on
> the physical device.

This phone has a **broken screen**, so the port is used and debugged headless
(USB RNDIS/SSH, USB ACM `ttyGS0` / Windows COM16, and Wi-Fi). Many peripherals
were not ported because the screen does not work and the project focuses on
headless use: display, touchscreen, cameras, flashlight/torch (the color
notification LED is supported), audio, haptics, modem, GPS, NFC, sensors,
SSP/barometer and OTG.

**Authoritative works / doesn't-work matrix: see [`STATUS.md`](STATUS.md).**

## Releases

| Item | Path | Size | SHA256 |
|---|---|---|---|
| **Boot image v35 (current build: s2mu004 charger re-asserts BUCK on VBUS while charging is disallowed; hardware verification pending)** | `C:\jackpot2lte\boot-jackpot2lte-v35.img` | 13561856 | `eeaef1e98c50c7070955bbf60a2206b0c07bacd9a4e6a5ab6b9e99c4b07433c1` |
| Boot image v34 (previous / fallback: `CONFIG_SUSPEND=y` - s2idle; RTC alarm + Power-key wake verified) | `C:\jackpot2lte\boot-jackpot2lte-v34.img` | 13561856 | `08dfbe87f2f6b79298895f7333f4b749461d50e880f5f2d1d36313e88d5a4abf` |
| Boot image v33 (RTC alarm IRQ storm fix) | `C:\jackpot2lte\boot-jackpot2lte-v33.img` | 13557760 | `91c0340c656fb250c2faf06dba05f615bc8628f87fb6bcbb0b4569e7d1191e46` |
| Boot image v32 (wakeup EINT `GIC_SPI 16`, RTC RUDR read fix, UDR poll, crypto enabled; alarm IRQ fired but hung) | `C:\jackpot2lte\boot-jackpot2lte-v32.img` | 13492224 | `36d5d0e245a558b7d7773cf8a55ccc2d7b08f509171af2eacd2780babc96f281` |
| Boot image v30 (PMU poweroff at `0x330c`) | `C:\jackpot2lte\boot-jackpot2lte-v30.img` | 12865536 | `30a812141878b40cd99a732ea7265f3d33d61c83857476c98956cf8d684fc235` |
| Boot image v28 (watchdog clock fix + P2P wiphy deadlock fix + charger shutdown hook) | `C:\jackpot2lte\boot-jackpot2lte-v28.img` | 12865536 | `8ef4966c387a345ece894056e1538f402758cafe324207376c646e0085a5c5b3` |
| Boot image v27 (warm-reboot charger shutdown hook) | `C:\jackpot2lte\boot-jackpot2lte-v27.img` | 12865536 | `ffec60c8efc08f9895c7176efff43e3cfe2177050833c0294c3707d17ba0c78e` |
| Boot image v25 (full battery/charger, LED patterns, watchdog, cpuidle) | `C:\jackpot2lte\boot-jackpot2lte-v25.img` | 12865536 | `7d846997b3542ca307ebddb79188c78fa700a774ba6f587202a4e13a6f10ad99` |
| Known-good v22 | `C:\jackpot2lte\boot-jackpot2lte-v22.img` | 12380160 | `481ea719edb4c9f8378018d0c8020566f8c30585d2b97a20db60abf522778527` |
| **Rootfs tar (current: previous rootfs + openssl, cryptsetup, fscryptctl, keyutils)** | `C:\jackpot2lte\rootfs-jackpot2lte.tar.gz` | 38158613 | `1be1bfecc6a0779e6c46cfa68ea449e783f8e1a68f27a679342706b948f43a19` |
| ACPM fvp DVFS plugin firmware | `/lib/firmware/exynos7885_acpm_fvp.fw` (also in initramfs) | 12288 | `3793478b6df52fe760a89cbcfb258a9c489365ee2d13d9dae8df2f161abadb61` |

Running kernel on the phone: `7.4.0+ #26 SMP PREEMPT Fri Dec 25 01:32:47 +04 2026 aarch64` (boot v34). Boot v35 is built and published; hardware verification (including cable replug) is pending flashing.

### v35 / current build highlights
- **Charge-control threshold fix (`s2mu004-charger`):** the S2MU004 PMIC can enter CHG mode on VBUS attach even when the driver previously selected BUCK. The driver's cached `mode_charging` flag stayed false while the hardware was charging, so a charge-control limit stopped holding after a cable replug. Patch `0004` re-asserts BUCK on every poll while VBUS is present and charging is disallowed. Built from tree `8229a238`; hardware verification after flashing is pending.

### v34 / previous status highlights
- **Suspend works as s2idle (`freeze`), not deep suspend-to-RAM:** v34 enables `CONFIG_SUSPEND=y`, `CONFIG_PM_SLEEP=y`, `CONFIG_HOTPLUG_CPU=y`. `/sys/power/state` = `freeze mem`, `/sys/power/mem_sleep` = `[s2idle]`. Firmware reports PSCI v0.1 with no `SYSTEM_SUSPEND`, so there are no platform suspend ops and `mem` aliases to s2idle (RAM stays powered; no deep SoC sleep).
- **RTC alarm wake from s2idle verified:** manual test (armed +15 s, `echo freeze`) resumed in 14 s; `rtcwake -u -d rtc0 -m freeze -s 10 -v` returned `rc=0` after 11 s; `wakealarm` cleared, RTC alarm IRQ stable, `suspend_stats` `success=3 fail=0`.
- **Power button wake from s2idle verified:** freeze with no alarm, short Power press → resumed after 14 s; `gpio-keys` wake counted; kernel logs `wake enabled for irq 60 (gpa1-7)` and `wake enabled for irq 49 (gpa2-0)`.
- **After resume:** Wi-Fi ping/SSH works at wake time; USB RNDIS + SSH recover without replugging (a few seconds ARP settle).
- **Caveat:** entering `freeze` with no pending wake source leaves the device asleep until an alarm or wake key/event. `wdtguard` stops petting while suspended and the hardware watchdog keeps counting (accepted timeout 30 s; 120 s was rejected).
- **Rootfs tar with crypto packages is reinstall-verified:** `tools\reinstall-rootfs.ps1` ran with the current tar `1be1bfec…3a19`, SHA matched, p25 wiped/extracted, rebooted to v34, USB + Wi-Fi SSH up, crypto binaries present; `/root` clean.

### v29–v33 / retained highlights
- **RTC read time fixed:** S2MPU08 shadow registers refreshed via RUDR; reads track system time.
- **RTC alarm IRQ fixed:** the Exynos 7885 `wakeup-interrupt-controller` node now uses `GIC_SPI 16` (was wrongly `GIC_SPI 130`; current `exynos7885.dtsi` still uses `GIC_SPI 130` for the separate `pinctrl_dispaud` node, which is correct); S2MPU08 alarm on `gpa2-0` now delivers to `rtc-alarm0`.
- **Alarm hang fixed in v33:** alarm handler masks RTCA0, stops/disables the alarm, clears pending, unmasks; verified alarm at +8 s fires once, clears `wakealarm`, and leaves the phone responsive.
- **Poweroff:** cuts power and stays off on battery. While USB/charger is connected the PMIC auto-powers the board back on in ~8–14 s.
- **RTC alarm does NOT power on from hard poweroff:** alarm armed for 21:23:37 UTC on battery, phone stayed off; booted only at 21:25:35 UTC after manual Power press. IRQ works while running, not as a power-on source from `poweroff -f`.
- **Battery-only operation verified:** `online=0`, `status=Discharging`, 99%, −239…−265 mA, 30–31 °C, Wi-Fi SSH reachable.
- **Crypto verified:** AF_ALG 7/7 (AES-ECB/CBC/XTS, GCM NIST vector, SHA-1/256, HMAC-SHA256), dm-crypt/LUKS2 `aes-xts-plain64` 512-bit round-trip + wrong-passphrase rejection, ext4 fscrypt v2 AES-256-XTS contents + AES-256-CTS filenames, OpenSSL 3.5.10 round-trip/speed (~1.32 GB/s AES-XTS, ~896 MB/s SHA-256), keyctl.
- **Video/GPU not supported:** no DRM/V4L2/media/codec/GPU drivers configured or devices; CPU-only software only.
- **Rootfs tar updated** with crypto packages and **reinstall-verified end-to-end** via COM16 + initramfs recovery (2026-12-25).

### Verified working
- **Core**: Exynos 7885 boot, eMMC (`mmcblk0`), 8 CPUs online, 4 GB RAM.
- **USB peripheral**: composite configfs gadget `g1`, RNDIS `usb0` + ACM `ttyGS0`;
  Windows host RNDIS IP `10.0.0.1`, phone `10.0.0.2/24`; SSH `root@10.0.0.2`;
  serial console on COM16 (115200 8N1) with getty login on `ttyGS0`.
- **Wi-Fi client**: `wlan0` (Maxwell SCSC), NetworkManager profile saved on p25;
  connected to `<home-wifi>`, DHCP address seen `<phone-wifi-ip>/24`, ping 1.1.1.1 OK.
- **Wi-Fi AP**: `hostapd`, `hostapd_cli`, `dnsmasq` installed in rootfs and
  `/usr/local/bin/wifi-ap` helper. v28 test: AP started on `swlan0` (`state=ENABLED`,
  BSSID `<ap-bssid>`), a PC associated on WPA2-PSK and received DHCP lease
  `192.168.50.95/24` (4-way handshake M4 logged). With `wlan0` STA connected the
  SAP followed the STA channel (5 GHz channel 40, `freq=5200`); with `wlan0`
  disconnected it started on 2.4 GHz channel 6 (`freq=2437`, `channel=6`) as
  configured. `wifi-ap` serves local subnet `192.168.50.0/24` + DHCP
  `192.168.50.10-100`; NAT/WAN forwarding is not configured. A quick ping from
  the test client to `192.168.50.1` timed out (association + DHCP lease are
  verified; full IP connectivity/NAT still to investigate if needed).
- **Wi-Fi P2P**: SCSC supports `P2P-client` and `P2P-GO` interface modes, max 3
  interfaces. v28 fixed a cfg80211 wiphy mutex self-deadlock on dynamic interface
  add/remove (`register_netdevice()`/`unregister_netdevice()` called from
  `add_virtual_intf`/`del_virtual_intf` while cfg80211 holds wiphy mutex).
  `/usr/local/bin/wifi-p2p` helper uses a dedicated `wpa_supplicant` on `p2p0`.
  Verified: `p2p_find` discovers peers (e.g. an HP Neverstop Laser MFP),
  `p2p_group_add` creates `p2p-p2p0-0` (`type P2P-GO`, SSID `DIRECT-xx`), and
  `p2p_group_remove` removes it cleanly. Full join/invitation against a second
  P2P device is untested.
- **Bluetooth**: `hci0` up/running, name `jackpot2lte`, LE scan works (pairing untested).
- **Buttons**: `/dev/input/event0` gpio-keys: Volume Up 115, Volume Down 114, Power 116.
- **Notification LED**: `/sys/class/leds/s2mu004:rgb` (RGB `multi_intensity`, max 255).
  Driver supports hardware blink (`blink_set`), standard pattern trigger and LED
  triggers. Verified solid red, timer trigger (`delay_on=500`/`delay_off=500`),
  a 10-second RGB rainbow, and trigger list includes `timer oneshot heartbeat
  default-on transient panic netdev pattern` plus battery/charger triggers.
- **Battery / charger (v25+)**:
  - `s2mu004-charger` + `s2mu004-fuel-gauge` (fuel gauge is supplier to charger).
  - MUIC BC1.2 rescan implemented; on PC USB SDP `in=500 mA / chg=500 mA`,
    `usb_type=Unknown [SDP] DCP CDP`, `health=Good`. Policy: DCP sets 1500 mA
    input / 1800 mA charge, CDP 1500/1500 (wall DCP test pending).
  - NTC scaling fixed in v25; battery reads ~31–32 °C (e.g. `temp=316`).
  - Fuel gauge reports `TEMP`, `TEMP_AMBIENT`, `CHARGE_FULL` (3.5 Ah),
    `CHARGE_FULL_DESIGN`, `CHARGE_COUNTER`, `ENERGY_*`, `CAPACITY`, `TECHNOLOGY=Li-ion`,
    `HEALTH=Good`, `PRESENT=1`, `TIME_TO_FULL_NOW` while charging, and charge
    control thresholds `charge_control_start_threshold` / `charge_control_end_threshold`.
    Threshold test (start=90/end=92) completed and reset to 0/100; charger holds
    charging off in BUCK mode while above the end threshold. v35 fixes re-asserting
    BUCK mode after a cable replug when the PMIC entered CHG mode on VBUS attach.
  - Charger stops charging outside 0–50 °C (cold stop <5 °C, recover 10 °C;
    warm/cool current/float derating), decodes `SC_STATUS0/1/3` faults and health,
    and reads battery temp/thresholds/capacity by name.
  - Thermal zones: `s2mu004-fuel-gauge`, `cpu-thermal`, `battery-thermal`,
    `ap-thermal`, `wf-thermal` (battery ~31 °C, AP ~34 °C, CPU ~36 °C idle).
- **CPU frequency scaling**: `cpufreq-dt` + `schedutil` (also `powersave`,
  `performance`):
  - `policy0` (cpu0-5, Cortex-A53, CPUCL1): 449000 … 1690000 kHz
  - `policy6` (cpu6-7, Cortex-A73, CPUCL0): 936000 … 1768000 kHz
  - ACPM `fvp` plugin loaded/attached (`exynos7885_acpm_fvp.fw`); tested
    performance 1690/1768 MHz, powersave 449/936 MHz, schedutil dynamic.
- **Thermal**: `exynos7885_tmu`, zones `cpu-thermal`, `ap-thermal`, `wf-thermal`,
  trips 75 °C big-core throttle, 90 °C all-core throttle, 110 °C critical;
  cooling devices `cpufreq-cpu0`/`cpufreq-cpu6`. Tested with 8× `yes` for 80 s:
  big cores throttled 1768→1664→1560 MHz, returned to state 0 after load.
  Energy model enabled (`CONFIG_ENERGY_MODEL`, estimated OPP voltages/Hi3660 coefficients).
- **Watchdog**: `s3c2410-wdt` variant `samsung,exynos7885-wdt` (bit 24 reset,
  oscclk source), DT `timeout-sec = <30>`, `CONFIG_WATCHDOG_SYSFS=y`.
  v26 fixed the gate: `watchdog@10060000` uses `CLK_GOUT_WDT1_PCLK`
  (`GATE_WDT_CLUSTER1`), not WDT_CLUSTER0. `/sys/class/watchdog/watchdog0/`:
  `state=inactive timeout=30 nowayout=0`. Verified `/dev/watchdog` open,
  `WDIOC_SETTIMEOUT`, `WDIOC_KEEPALIVE`, magic close and state transitions;
  verified real expiry (5 s) resets the phone and next boot reports
  `bootstatus=32` (`WDIOF_CARDRESET`).
- **cpuidle**: `psci_idle` driver with `WFI`, `cpu-sleep-boot`, `cpu-sleep`
  states; observed active usage on cpu0/4/6. MCT local timers `mct_tick0`..`mct_tick7`
  fire; clocksource `arch_sys_counter` (mct-frc registered then switched); no panic.
- **Warm reboot**: v27 added `s2mu004-charger` shutdown hook that forces
  `SC_CTRL0` back to BUCK mode before reset. Verified warm reboot with charging
  active at reset; without it, leaving the charger in CHG mode at reset made
  S-Boot never bring up USB/Wi-Fi until a long Power-button reset (empirical;
  exact S-Boot cause unknown).

### Not ported (broken screen / out of scope)
The screen does not work, so display and touchscreen were not ported, and many
other peripherals were left out of this headless port: cameras, flashlight/torch
(color notification LED is supported), audio, haptics, modem, GPS, NFC, sensors,
SSP/barometer and OTG. microSD automount rule is installed but card testing is
pending (user will test later).

## Login / network reference

- SSH login: `root` or a regular user; password is not stored in this repo. Helper scripts read it from `JP_PASSWORD` (or a `-Password` parameter). SSH permits password login.
- Phone USB: `ssh root@10.0.0.2`, HTTP fetch from Windows host `http://10.0.0.1:8000/...`.
- Windows RNDIS interface: `Ethernet 8` = `10.0.0.1/24`.
- Phone Wi-Fi: usually `<phone-wifi-ip>` (DHCP on <home-wifi>).
- USB console: Windows COM16, 115200 8N1 (mainline ACM VID `0525:PID a4a7`).
  TWRP/OrangeFox recovery USB is VID `04E8:PID 6860`, COM12 / TCP 5556; mainline also has TCP 5557.
- Phone partitions: `p12` = 32 MiB BOOT, `p25` = ext4 rootfs.
- Wi-Fi AP helper: `wifi-ap start [ssid] [passphrase] | stop | status`
  (defaults are built into the on-device helper; override SSID/passphrase, gateway `192.168.50.1/24`).
- Wi-Fi P2P helper: `wifi-p2p start|stop|status|find [timeout]|peers|peer <addr>|group-add|group-remove [ifname]|cli <wpa_cli args...>`.

## Wi-Fi AP / P2P quick use

```sh
# AP + DHCP on swlan0 (WPA2-PSK)
wifi-ap start                         # default ssid/passphrase
wifi-ap start MyAP 'my-passphrase'    # custom SSID [8..63 char passphrase]
wifi-ap status
wifi-ap stop

# P2P device on p2p0 (does not disturb NetworkManager's wlan0 connection)
wifi-p2p start
wifi-p2p find                         # or: wifi-p2p find 10
wifi-p2p peers
wifi-p2p peer <peer-mac>
wifi-p2p group-add                    # autonomous P2P-GO, group iface p2p-p2p0-0
wifi-p2p status
wifi-p2p group-remove
wifi-p2p stop
```

P2P `p2p_find` uses `ap_scan=1`; dmesg may print
`slsi_p2p_vif_activate: Probe Response IEs not available for ROC` warnings, which
did not prevent peer discovery or group creation. `swlan0` and `p2p0` remain
unmanaged by NetworkManager; the helpers configure them directly.

## Boot image layout (important)

- Android boot image header v1, page size 2048, base 0; offsets:
  kernel `0x10008000`, ramdisk `0x11000000`, second `0x10f00000`, tags `0x10000100`;
  os_version 11.0.0, patch level 2023-01. Must stay `<= 32 MiB`.
- uniLoader: `TEXT_BASE=0x87000000`, `RAMDISK_ENTRY=0x84000000`,
  **`PAYLOAD_ENTRY=0xA0000000`**.
- **Never load the kernel back at `0x90000000`**: S-Boot places the Exynos
  Characteristic Table (ECT, 0x19000 bytes) there and the ACPM fvp DVFS plugin
  reads it; overwriting it causes an ACPM hard fault. The DT reserves
  `ect@90000000` with `no-map` in `exynos7885-jackpot2lte.dts`.
- Kernel & DTB need 48-bit VA/PA (`CONFIG_ARM64_VA_BITS_48`, `CONFIG_ARM64_PA_BITS_48`).
- Reboot path: `syscon-reboot-mode` writes PMU INFORM3; `/usr/local/bin/reboot-mode normal`;
  S-Boot treats reset as reboot when INFORM2 = `0x12345678` (set by uniLoader + rootfs).
- Charger is forced to BUCK in the charger driver's `shutdown` hook so S-Boot
  boots normally after a software reboot while charging.
- Watchdog: opening `/dev/watchdog` stops on magic close; omitting magic close
  leaves it armed and resets after the configured timeout. DT default is 30 s;
  `WDIOC_SETTIMEOUT` changes it per open. Watchdog reset sets `bootstatus=32`.

## Flashing a new boot image (preferred, from running mainline)

1. Build and pack a new image (in WSL), e.g. `v29` — see build section.
2. Make sure the phone is on USB (RNDIS up, SSH `10.0.0.2` reachable).
3. From Windows PowerShell:

```powershell
powershell -ExecutionPolicy Bypass -File C:\jackpot2lte\tools\flash-boot.ps1 boot-jackpot2lte-v29.img
```

`flash-boot.ps1` ensures `tools\jp-httpd.ps1` is serving only the requested
boot image from `C:\jackpot2lte` on the USB RNDIS host address `10.0.0.1:8000`
only (it checks the server identity via `/__health` and downloads the image
over HTTP to verify its SHA256 before flashing), then runs `tools/flash-boot.sh`
in WSL `jackpot2lte`.
The script:
`wget` on phone → SHA256 check → `dd` to `/dev/mmcblk0p12 bs=1048576 conv=fsync`
→ readback SHA256 check → `sync; /usr/local/bin/reboot-mode normal` → waits for SSH.

Manual equivalent on phone:

```sh
wget -q -O /tmp/boot.img http://10.0.0.1:8000/boot-jackpot2lte-v28.img
sha256sum /tmp/boot.img
dd if=/tmp/boot.img of=/dev/mmcblk0p12 bs=1048576 conv=fsync
sync
head -c <size> /dev/mmcblk0p12 | sha256sum
/usr/local/bin/reboot-mode normal
```

## Rootfs reinstall (wipes p25, keeps boot)

Host automation via serial COM16:

```powershell
powershell -ExecutionPolicy Bypass -File C:\jackpot2lte\tools\reinstall-rootfs.ps1
```

It verifies the HTTP server identity and downloads `rootfs-jackpot2lte.tar.gz`
over the USB RNDIS address to check its SHA256, logs in on COM16 (or uses the
recovery shell), runs `reinstall` on the phone, waits for the initramfs recovery
shell, downloads the tar on the phone, checks SHA256, test-reads the archive
(`tar -tzf`, required entries, no absolute/`..` paths, uncompressed size) and
checks free space on `/newroot`, confirms that `/newroot` is an ext4 mount of
`/dev/mmcblk0p25` (not a plain directory), wipes/extracts it, reboots, and
verifies SSH password authentication.
Verified end-to-end with the current rootfs tar (`1be1bfec...3a19`, size
38158613) on 2026-12-25: download SHA matched, p25 wiped/extracted, phone
rebooted to v34, USB RNDIS + Wi-Fi SSH came up, `openssl`/`cryptsetup`/
`fscryptctl`/`keyctl` present, `wlan0` reconnected to `<home-wifi>`
(`<phone-wifi-ip>`). The previous tar (`715b5204...c6b9`) was also verified twice
earlier. The saved profile lives at
`/etc/NetworkManager/system-connections/<wifi-profile>.nmconnection` inside the
rootfs tar.

How recovery works: `reinstall` on the phone creates `/.recovery`, syncs, and
runs `reboot-mode normal`. The initramfs init sees `/.recovery` on p25, mounts
p25 at `/newroot`, brings up RNDIS `10.0.0.2`, gives a shell on `ttyGS0`, and
waits. After extraction, `/bin/reboot-mode normal` reboots to the new rootfs.

Manual recovery shell commands (COM16). Before wiping, confirm that `/newroot`
is the ext4 mount of `/dev/mmcblk0p25` (the reinstall script refuses otherwise):

```sh
grep '^/dev/mmcblk0p25 /newroot ext4 ' /proc/mounts
wget -q -O /tmp/rootfs.tar.gz http://10.0.0.1:8000/rootfs-jackpot2lte.tar.gz
sha256sum /tmp/rootfs.tar.gz
cd /newroot && rm -rf * .[!.]* 2>/dev/null
tar -xzf /tmp/rootfs.tar.gz -C /newroot
sync
/bin/reboot-mode normal
```

Rebuild the rootfs tar after editing `~/pmos-rootfs`:

```bash
sudo tar --numeric-owner -C ~/pmos-rootfs -czpf /mnt/c/jackpot2lte/rootfs-jackpot2lte.tar.gz .
sha256sum /mnt/c/jackpot2lte/rootfs-jackpot2lte.tar.gz
```

Rootfs currently includes `hostapd`, `hostapd_cli`, `dnsmasq`, `openssl`,
`cryptsetup` (+ `device-mapper`), `fscryptctl`, `keyutils` (+ `keyutils-libs`),
`/usr/local/bin/wifi-ap`, `/usr/local/bin/wifi-p2p` and
`/etc/wpa_supplicant/p2p0.conf`. Note: `hostapd`/`dnsmasq`/`fscryptctl`/`keyutils`
APKs were installed locally into the chroot because WSL outbound network was
unavailable/timed out; `openssl`/`cryptsetup` came from the earlier chroot apk
install. All are present in the current tar and on the live phone, so no
on-device `apk add` is needed for those packages.

Firmware `/lib/firmware/exynos7885_acpm_fvp.fw` must exist in both
`~/initramfs-v4/lib/firmware/` (so ACPM probes at boot) and `~/pmos-rootfs/lib/firmware/`
(for the installed rootfs).

## Battery / charger / LED / watchdog / cpuidle quick checks

```sh
# Battery & charger
for f in /sys/class/power_supply/s2mu004-fuel-gauge/*; do [ -f "$f" ] && echo "$(basename $f)=$(cat $f 2>/dev/null)"; done
cat /sys/class/power_supply/s2mu004-charger/uevent
cat /sys/class/thermal/thermal_zone*/type /sys/class/thermal/thermal_zone*/temp
# Charge limit: hold charging off above capacity 92, resume at <= 90
GA=/sys/class/power_supply/s2mu004-fuel-gauge
echo 90 > $GA/charge_control_start_threshold
echo 92 > $GA/charge_control_end_threshold
# Reset: echo 0 > $GA/charge_control_start_threshold; echo 100 > $GA/charge_control_end_threshold

# RGB LED patterns
LED=/sys/class/leds/s2mu004:rgb
echo 255 0 0 > $LED/multi_intensity     # solid red (R G B, max 255)
echo 255 > $LED/brightness
echo timer > $LED/trigger; echo 500 > $LED/delay_on; echo 500 > $LED/delay_off
echo none > $LED/trigger; echo 0 > $LED/brightness

# Watchdog
cat /sys/class/watchdog/watchdog0/{state,timeout,nowayout,bootstatus}
# Cpuidle
for c in /sys/devices/system/cpu/cpu0/cpuidle/state*; do echo "$c $(cat $c/name) $(cat $c/usage)"; done
```

The rainbow script used on the phone is `/tmp/rainbow.sh` (WSL) and ran for 10 s
with `multi_intensity` color cycling; LED left off afterward.

## Build environment (WSL distro `jackpot2lte`, at `D:\WSL\jackpot2lte`)

WSL outbound network/DNS is unavailable; download new files from Windows
(`Invoke-WebRequest` / browser) and copy into the distro.

Paths:
- `~/linux` — mainline Linux 7.4.0 merge (`19ccdec18`) on branch `jackpot2lte-wip`;
  base port commit `fbf7f4ba9`, feature commit `e5db4f746`
  (`arm64: exynos7885: jackpot2lte: battery/charger, LED patterns, watchdog, cpuidle, Wi-Fi AP/P2P`),
  current HEAD `1f0c135e9` (`power: supply: s2mu004-charger: reassert BUCK mode while charging is disallowed`).
- `~/uniLoader` — uniLoader with `board/samsung/board-jackpot2lte.c` and
  `configs/jackpot2lte_defconfig` (`PAYLOAD_ENTRY=0xA0000000`, `TEXT_BASE=0x87000000`,
  `RAMDISK_ENTRY=0x84000000`).
- `~/initramfs-v4` — initramfs root (`init` generated from `tools/jp-init-rootfs.sh`,
  busybox, `usb-dhcpd`, `reboot-mode`, `mmio`, `recovery`, `lib/firmware/...fw`).
- `~/pmos-rootfs` — Alpine 3.25.1 rootfs chroot (OpenRC + eudev + NetworkManager +
  wpa_supplicant + BlueZ + OpenSSH + chrony + hostapd + dnsmasq; runlevels/config
  already applied).
- `~/mkbootimg-src/mkbootimg.py`, `~/empty_ramdisk`.
- `~/sm-t510-ubuntu` — Exynos 7885/7904 reference patches/README.
- Downstream refs: `~/downstream*`, `~/NOTES-JACKPOT2LTE.md`.

Kernel config: current saved copy at `tools\configs\kernel-config-v35` (same config as v34; older
v34/v33/v32/v28/v23 also saved). Key features:
`eudev`-compatible userspace syscalls, `EXT4`, `MMC_DW_EXYNOS`, USB gadget
configfs (RNDIS+ACM), `PHY_EXYNOS5_USBDRD`, `USB_DWC3_EXYNOS`, `I2C_EXYNOS_SPEEDY`,
SCSC Wi-Fi/BT (`SCSC_WLAN`, `SCSC_BT`, `CFG80211`, `BT`; AP/P2P enabled),
`S2MU004` charger/fuel gauge/RGB LED, `S2MPU08` regulators,
`EXYNOS_ACPM_PROTOCOL`, `EXYNOS_ACPM_CLK`, `MAILBOX`, `EXYNOS_MBOX`,
`CPU_FREQ`, `CPUFREQ_DT`, `CPUFREQ_DT_PLATDEV`,
`CPU_FREQ_DEFAULT_GOV_SCHEDUTIL`, `ENERGY_MODEL`, `SCHED_MC`, `THERMAL`,
`THERMAL_OF`, `CPU_THERMAL`, `CPU_FREQ_THERMAL`, `EXYNOS7885_THERMAL`, `PM`,
`IIO`, `EXYNOS_ADC`, `GENERIC_ADC_THERMAL`, `WATCHDOG`, `S3C2410_WATCHDOG`,
`WATCHDOG_SYSFS`, `CPU_IDLE`, `ARM_PSCI_CPUIDLE`, `CPU_PM`, `NO_HZ_IDLE`,
`DT_IDLE_STATES`, `LEDS_TRIGGERS` (timer/oneshot/heartbeat/default-on/transient/panic/netdev/pattern).
Crypto/block additions in v32/v33: `CRYPTO_SELFTESTS`, ARMv8 CE AES (`AES_ARM64_CE_BLK`,
`AES_ARM64_NEON_BLK`, `AES_ARM64_BS`, `AES_ARM64_CE_CCM`, `GHASH_ARM64_CE`), AES modes
CBC/CTR/CTS/XTS/HCTR2/XCTR/GCM/CCM/SEQIV/ESSIV, ChaCha20/ChaCha20-Poly1305, SHA-1/256/512/3,
HMAC, MD5, BLAKE2B, CRC32/CRC32C, DRBG, Jitterentropy, AF_ALG user API (`HASH`/`SKCIPHER`/`AEAD`/`RNG`),
`BLK_DEV_DM`, `DM_CRYPT`, `DM_VERITY`, `BLK_DEV_LOOP`, `FS_ENCRYPTION`, `FS_VERITY`, `KEYS`.
v34 adds `CONFIG_SUSPEND=y`, `CONFIG_PM_SLEEP=y`, `CONFIG_HOTPLUG_CPU=y`
(s2idle only; `mem` aliases to s2idle because PSCI v0.1 has no `SYSTEM_SUSPEND`).
`CONFIG_HIBERNATION` is not set.
No DRM/V4L2/media/codec/GPU drivers are enabled (video/GPU unsupported).

Rebuild kernel:

```bash
wsl -d jackpot2lte -- bash -c 'cd ~/linux && make ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- -j$(nproc) Image dtbs'
```

Re-apply cpufreq/thermal config options if needed:

```bash
wsl -d jackpot2lte -- bash /mnt/c/jackpot2lte/tools/enable-cpufreq-thermal.sh
```

Pack boot image:

```bash
wsl -d jackpot2lte -- bash /mnt/c/jackpot2lte/tools/jp-pack.sh v35
```

`jp-pack.sh` rebuilds `~/initramfs-min.cpio.gz` from `~/initramfs-v4` and
`tools/jp-init-rootfs.sh`, copies `Image` + `exynos7885-jackpot2lte.dtb` +
initramfs into `~/uniLoader/blob/`, builds uniLoader, runs `mkbootimg.py`, checks
size `<= 32 MiB`, prints SHA256, and copies the result to `C:\jackpot2lte`.

## Reproducing the v35 build (source, DTS, config, patches)

- **Kernel source:** branches `jackpot2lte-wip` (default) and `master` in
  <https://github.com/Oleg325/jackpot2lte-linux/tree/jackpot2lte-wip>
  (both at HEAD `1f0c135e9`, base `19ccdec18`). It adds the SM-A730F `exynos7885-jackpot2lte.dts`
  (the upstream `exynos7885-jackpotlte.dts` is the SM-A530F Galaxy A8), puts the
  `exynos7885-jackpot2lte.dtb` target in `arch/arm64/boot/dts/exynos/Makefile`, and
  fixes the wakeup EINT interrupt to `GIC_SPI 16` in
  `arch/arm64/boot/dts/exynos/exynos7885.dtsi` (`GIC_SPI 130` remains on the
  separate `pinctrl_dispaud` node).
- **Exact DTS snapshots:** `tools/dts/exynos7885-jackpot2lte.dts` and
  `tools/dts/exynos7885.dtsi` (copies of the v35 kernel tree).
- **Kernel config:** `tools/configs/kernel-config-v35` (matches the build `.config`; identical to v34).
- **Patches used for v35:** `tools/patches/0001..0004` (kernel; `git am` on
  `19ccdec18`; `0004` fixes the charger BUCK-mode re-assert on cable replug),
  plus `tools/patches/0001-board-samsung-...patch` for uniLoader.
- **Reproducible build:** `bash tools/rebuild-from-patches.sh [workdir] [jobs]`
  clones `torvalds/linux`, checks out `19ccdec18`, applies the four kernel
  patches, verifies the resulting tree hash (`8229a238…`), installs the v35
  config, runs `olddefconfig`, and builds `Image` + `exynos7885-jackpot2lte.dtb`;
  it also patches uniLoader (`ebfce2a`, same content as `4b616be`). The resulting
  DTB hash (`14a245be…`) matches the DTB embedded in `boot-jackpot2lte-v35.img`.
- **Manifest:** `tools/v35-manifest.txt` lists hashes of the DTS, config, patches,
  DTB, Image and boot image; `tools/v34-manifest.txt` is retained for the previous
  release.

## Tools (`C:\jackpot2lte\tools\`)

- `flash-boot.ps1` / `flash-boot.sh` — SHA-verified direct `dd` boot flash from a
  running phone over USB RNDIS + SSH, then reboot and wait for SSH.
- `jp-pack.sh` — pack kernel + DTB + initramfs + uniLoader into boot image.
- `jp-init-rootfs.sh` — source of the initramfs `/init` (gadget, DHCP, recovery marker, switch_root).
- `jp-httpd.ps1` - tiny HTTP server bound only to the USB RNDIS address `10.0.0.1:8000`; rejects `0.0.0.0`/`::`; serves only `/__health` and files explicitly passed in `-AllowedFiles` (default: `rootfs-jackpot2lte.tar.gz`; `flash-boot.ps1` passes only its boot image, `reinstall-rootfs.ps1` only its rootfs archive); resolves the canonical root and final file handle path so Windows symlinks/junctions cannot escape the root.
- `reinstall-rootfs.ps1` - COM16-driven rootfs reinstall automation (needs `jp-httpd.ps1` alongside); verifies server identity/archive hash, test-reads archive structure and free space, verifies p25 ext4 mount at `/newroot`, and checks SSH auth.
- `ssh-check.sh` - checks password SSH authentication via `JP_PASSWORD` (used by `reinstall-rootfs.ps1`).
- `serial-login.ps1` — login over COM16 and run a command
  (`-Cmd "uname -a"`); reads the password from `JP_PASSWORD` (or `-Password`).
- `capture-com16.ps1` — serial log capture / sysrq reboot helper.
- `jp-v21.sh` — kernel config feature script used before v23.
- `enable-cpufreq-thermal.sh` — enable ACPM/cpufreq/thermal/energy-model configs.
- `configs/kernel-config-v35` (current, identical to v34; older v34/v33/v32/v28/v23), `configs/uniloader-jackpot2lte_defconfig` - saved configs.
- On-device helpers (in rootfs, not in `tools\`): `/usr/local/bin/wifi-ap`, `/usr/local/bin/wifi-p2p`.
- `tools\bin\` holds the aarch64 test helpers `cryptotest`, `memrw`, `pmicreg`, `rtc_dump`, `rtcprobe`; `tools\wdtguard` is the watchdog guard binary. Partition dumps `pit.txt`/`pit2.txt` are in `tools\`.
- `recovery\` holds the latest recovery images (`twrp-3.7.0_9-0-jackpot2lte.img`, `orangefox-recovery.img`); top-level `boot-jackpot2lte.img` is the stock boot-image backup; `heimdall-1.4.2\` is the download-mode flashing tool.

## Status / pending

Full works / doesn't-work matrix: [`STATUS.md`](STATUS.md).

- **RTC alarm while running (v33):** works; fires once, clears `wakealarm`, no hang.
- **RTC alarm from hard poweroff:** does **not** power the board back on. On battery,
  poweroff stays off; a manual Power press is required to boot. (Alarm latches in
  PMIC and is seen on boot, but does not re-enable the AP.)
- **Charge-control limit after cable replug (v35):** fixed in source/patch `0004`
  and baked into `boot-jackpot2lte-v35.img`; hardware verification after flashing
  is pending. v34 and earlier could keep charging after a cable replug if the PMIC
  entered CHG mode while the driver's cached mode flag was false.
- **Suspend (v34):** s2idle works (`rtcwake -m freeze -s 10` returned rc=0 after
  11 s; Power-key wake also verified; `suspend_stats` success=3 fail=0).
  Deep suspend-to-RAM is unavailable: PSCI v0.1, no `SYSTEM_SUSPEND`, no platform
  suspend ops; `mem` aliases to s2idle. See `STATUS.md` for details and the
  "no pending wake source" caveat.
- **Poweroff with USB/charger connected:** PMIC auto-powers the board on after
  ~8–14 s; unplug USB/charger to keep it off.
- **Wall-charger DCP >500 mA test: pending** (plug phone into wall charger and check
  over Wi-Fi SSH `root@<phone-wifi-ip>`:
  `dmesg | grep -iE 's2mu004|muic|cable change'` should show `dev1=0x40`;
  `/sys/class/power_supply/s2mu004-charger/uevent` should show `DCP`, input 1500000,
  constant charge 1800000; fuel-gauge current should exceed 500 mA; then verify detach/reattach
  returns to SDP 500 mA on PC). Battery was ~99–100% for most tests.
- **microSD test: deferred** by user (card detect `gpa0 7`, rule mounts to `/mnt/sdcard`).
- **Bluetooth pairing: not tested** (no second device); controller up, scans and
  Wi-Fi coexistence verified.
- **Wi-Fi AP:** association + DHCP lease verified, but ping to gateway
  `192.168.50.1` timed out; full IP connectivity/NAT beyond that not validated; no
  WAN forwarding configured. **P2P:** discovery + autonomous GO creation/removal
  verified; cross-device join/invitation untested.
- **Rootfs reinstall:** current rootfs tar with crypto packages is
  reinstall-verified end-to-end (COM16 + initramfs recovery, 2026-12-25).
- **Crypto:** all current tests pass (AF_ALG, dm-crypt/LUKS2, fscrypt, OpenSSL,
  keyctl); hardware SlimSSS/Hash/TRNG engines are not enabled/verified.
- **Video/GPU:** unsupported in this build (no drivers/devices; CPU software only).
- **Local git commits:** kernel `1f0c135e9` (current; s2mu004 charger BUCK-mode
  re-assert, `~/linux` branch `jackpot2lte-wip`), earlier `28776e506` (RTC fixes),
  `e5db4f746`; uniLoader `4b616be` (`~/uniLoader`,
  branch `master`); saved configs + this README/STATUS/tools are the backup.
