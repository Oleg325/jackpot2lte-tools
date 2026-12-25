# Galaxy A8+ (2018) `jackpot2lte` — works / doesn't work

Status date: **2026-12-25**
Running image: **boot v34** — kernel `7.4.0+ #26 SMP PREEMPT Fri Dec 25 01:32:47 +04 2026 aarch64`
Rootfs: Alpine Linux 3.25.1 on `/dev/mmcblk0p25`
Access: USB RNDIS SSH `root@10.0.0.2`, Wi-Fi SSH `root@<phone-wifi-ip>`, serial COM16 (115200 8N1)
Login: `root` or regular user (password set on the device, not stored in this repo)
AI assistance: much of the bring-up, driver work, scripts and documentation was done with AI assistance; hardware results were verified on the device.

Latest artifacts:
- `boot-jackpot2lte-v35.img` - size `13561856`, SHA256 `eeaef1e98c50c7070955bbf60a2206b0c07bacd9a4e6a5ab6b9e99c4b07433c1` (s2mu004 charger re-asserts BUCK on VBUS while charging is disallowed; built, hardware verification pending)
- Previous: `boot-jackpot2lte-v34.img` - size `13561856`, SHA256 `08dfbe87f2f6b79298895f7333f4b749461d50e880f5f2d1d36313e88d5a4abf` (adds `CONFIG_SUSPEND=y`, `CONFIG_PM_SLEEP=y`, `CONFIG_HOTPLUG_CPU=y` - suspend-to-idle / s2idle; current running image)
- `boot-jackpot2lte-v33.img` - size `13557760`, SHA256 `91c0340c656fb250c2faf06dba05f615bc8628f87fb6bcbb0b4569e7d1191e46`
- `rootfs-jackpot2lte.tar.gz` — size `38158613`, SHA256 `1be1bfecc6a0779e6c46cfa68ea449e783f8e1a68f27a679342706b948f43a19` (adds openssl, cryptsetup, fscryptctl, keyutils; reinstall-verified via COM16 + initramfs recovery on 2026-12-25)

---

## 1. Works (verified)

### Boot / core platform
- Exynos 7885 boot through Samsung S-Boot → uniLoader → mainline Linux Image + DTB + initramfs → ext4 rootfs on `p25`.
- 8 CPUs online (6× Cortex-A53 + 2× Cortex-A73), 4 GB RAM populated; 48-bit VA/PA.
- ACPM `fvp` DVFS plugin firmware loaded (`exynos7885_acpm_fvp.fw`); ECT at `0x90000000` preserved by DT `no-map`.
- CPU frequency scaling via `cpufreq-dt` + `schedutil` (also `powersave`, `performance`):
  - `policy0` (cpu0–5): 449–1690 MHz
  - `policy6` (cpu6–7): 936–1768 MHz
- `cpuidle` (`psci_idle`: WFI, cpu-sleep-boot, cpu-sleep) active; MCT timers and `arch_sys_counter` clocksource working.
- Thermal zones (`cpu-thermal`, `ap-thermal`, `battery-thermal`, `wf-thermal`, fuel gauge) and CPU cooling devices; energy model present.
- Buttons via `gpio-keys` (`/dev/input/event0`): Volume Up 115, Volume Down 114, Power 116.

### Storage
- eMMC (`/dev/mmcblk0`, 32 GB, HS200): 256 MiB write ≈ **73.4 MB/s**, read ≈ **149.1 MB/s**.
- `fstrim -v /` trimmed ≈ 24 GiB.
- Offline `e2fsck -f -y /dev/mmcblk0p25` repaired filesystem and booted normally; fsck recovery flow tested.
- Headless rootfs reinstall via COM16 + initramfs recovery flow tested twice with the previous rootfs tar and **verified end-to-end with the current tar** (`1be1bfec…3a19`): SHA matched, `/newroot` wiped/extracted, reboot to v34, USB + Wi-Fi SSH up, `/usr/bin/openssl`, `/sbin/cryptsetup`, `/usr/bin/fscryptctl`, `/bin/keyctl` present.

### Power / battery / charger
- `s2mu004-charger` + `s2mu004-fuel-gauge` working; battery properties readable: status, capacity, voltage, current, temperature (`temp` is millidegrees C, e.g. `310` = **31.0 °C**), health, charge_full 3.5 Ah, energy, thresholds.
- **Battery-only operation verified** (USB unplugged, `online=0`, `status=Discharging`): capacity 99%, current ≈ −239…−265 mA, voltage ≈ 4.29 V, battery 30.1–31.0 °C, `health=Good`; phone stayed reachable over Wi-Fi and SSH on battery alone.
- USB SDP charging: 500 mA input / 500 mA charge; charger reports Charging / Full and health Good.
- Charge-control thresholds tested (`start=90` / `end=92`, reset to 0/100); charging stops above end threshold. **v35 fix:** re-asserts BUCK mode on every poll while VBUS is present and charging is disallowed, so the PMIC cannot stay in CHG mode after a cable replug; hardware verification pending flashing.
- Thermal/charge soak (150 s, 8 CPU cores loaded): CPU peak **82 °C**, big cores throttled 1768→1664→1560 MHz; AP ≈55.8 °C; battery ≈32.6 °C; charger stayed Charging/Good.
- **Poweroff cuts power** (`PMU` poweroff at `0x330c`, mask `0x5200`). On battery with no charger it stays off.
- **USB/charger auto-power-on caveat:** while USB/charger is connected, the PMIC powers the board back on about **8–14 s** after poweroff (same class of behavior as SM-T510). Unplug USB/charger first if you want it to remain off.
- **Watchdog:** `s3c2410-wdt` with corrected `CLK_GOUT_WDT1_PCLK`; open, `WDIOC_SETTIMEOUT`, `WDIOC_KEEPALIVE`, magic close, state transitions verified; real 5 s expiry reset the phone and next boot reported `bootstatus=32` (card reset). Used as hardware guard during alarm tests.
- **RGB notification LED** (`s2mu004:rgb`): solid colors, `timer` trigger, `pattern`/LED triggers, 10 s RGB rainbow, battery/charger triggers verified; left off afterwards.

### RTC / alarm (fixed in v32/v33)
- **RTC read time fixed:** S2MPU08 shadow time registers refreshed via RUDR; consecutive reads track system time instead of freezing.
- **RTC alarm IRQ delivery fixed:** Exynos 7885 `wakeup-interrupt-controller` now uses `GIC_SPI 16` (was wrongly `GIC_SPI 130`); note that `GIC_SPI 130` remains correctly assigned to the separate `pinctrl_dispaud` node in the current `exynos7885.dtsi` and v34 DTB; S2MPU08 alarm IRQ on `gpa2-0` → `s2mpu08` → `rtc-alarm0` now arrives.
- **Alarm hang fixed (v33):** alarm IRQ handler masks RTCA0 at the PMIC, stops/disables the alarm, clears pending, then unmasks; prevents the level-IRQ storm that hung the phone on v32.
- Verified on v33: alarm armed for +8 s fired exactly on time; `rtc-alarm0` count went **1 → 2 and stopped**; `/sys/class/rtc/rtc0/wakealarm` cleared; RTC alarm became disabled (`enabled=0 pending=0`); phone stayed responsive; watchdog guard armed/disarmed cleanly.
- **This works while the system is running and as a wake source from s2idle suspend.** It is not a power-on-from-off wake — see "Does not work".

### Suspend / resume (s2idle, v34)
- `CONFIG_SUSPEND=y`, `CONFIG_PM_SLEEP=y`, `CONFIG_HOTPLUG_CPU=y` enabled in v34. `/sys/power/state` = `freeze mem`, `/sys/power/mem_sleep` = `[s2idle]`.
- **Important: only suspend-to-idle (`s2idle` / `freeze`) exists.** The boot firmware reports **PSCI v0.1** and does not provide `SYSTEM_SUSPEND`, so the kernel has no platform suspend ops for deep suspend-to-RAM. Writing `mem` is aliased to `s2idle` (the only `mem_sleep` mode); it does **not** power down RAM or enter a deep SoC sleep state.
- **Wake by RTC alarm — verified:**
  - Manual test: alarm armed for `21:39:59 UTC`, `echo freeze > /sys/power/state` at `21:39:45 UTC`; resumed at `21:39:59 UTC` (`elapsed_s=14`), `freeze_rc=0`, `wakealarm` cleared, RTC alarm IRQ delivered (`rtc-alarm0` on CPU4, stable, no IRQ storm), `suspend_stats/success=1 fail=0`.
  - `rtcwake -u -d rtc0 -m freeze -s 10 -v`: returned `rc=0` after 11 s, alarm fired at target time, `wakealarm` cleared, `suspend_stats/success=2 fail=0`.
  - RTC wakeup source registered as `s2mpu08-rtc` (wakeup enabled; `active_count` increments on each alarm).
- **Wake by Power button — verified:** armed no RTC alarm, entered `freeze`, short Power press resumed after 14 s (`freeze_rc=0`, `suspend_stats/success=3 fail=0`); `gpio-keys` wake event counted; kernel logs `wake enabled for irq 60 (gpa1-7)` and `wake enabled for irq 49 (gpa2-0)` during suspend.
- **Connectivity after resume:** Wi-Fi ping/SSH is reachable again at wake time; USB RNDIS (`usb0`, UDC `configured`) and USB SSH recover without replugging (ARP settle took a few seconds in one run).
- **Useful command:** `rtcwake -u -d rtc0 -m freeze -s 60` (or `echo freeze > /sys/power/state` only when an RTC alarm or a wake key/charger event is guaranteed). Do not enter `freeze` with no pending wake source — the device will stay asleep until an alarm or a wake-capable event occurs.
- **Watchdog note:** `wdtguard` userspace petting freezes during s2idle, so the hardware watchdog keeps counting. `WDIOC_SETTIMEOUT` accepted 30 s but rejected 120 s; keep any suspend shorter than the watchdog timeout if you rely on `wdtguard` as a safety net.
- `CONFIG_HIBERNATION` is not set; no hibernation.

### Crypto (verified on v33/v34)
- Kernel config has `CRYPTO_SELFTESTS=y`, `AES_ARM64_CE_BLK`, `AES_ARM64_NEON_BLK`, `AES_ARM64_BS`, `AES_ARM64_CE_CCM`, `GHASH_ARM64_CE`, generic CBC/CTR/CTS/XTS/HCTR2/XCTR/GCM/CCM/SEQIV/ESSIV/ChaCha20/ChaCha20-Poly1305/SHA-1/SHA-256/SHA-512/SHA-3/HMAC/MD5/BLAKE2B/CRC32/CRC32C/DRBG/Jitterentropy, `BLK_DEV_DM`, `DM_CRYPT`, `DM_VERITY`, `BLK_DEV_LOOP`, `FS_ENCRYPTION`, `FS_VERITY`, `KEYS`, AF_ALG user API (`HASH`, `SKCIPHER`, `AEAD`, `RNG`).
- CPU features: `fp asimd aes pmull sha1 sha2 crc32 cpuid`; `/proc/crypto` exposes CE-backed drivers including `ecb-aes-ce`, `cbc-aes-ce`, `ctr-aes-ce`, `xts-aes-ce`, `cts-cbc-aes-ce`, `essiv-cbc-aes-sha256-ce`, `gcm-aes-ce`, `rfc4106-gcm-aes-ce`, `ccm-aes-ce`, `ecb/cbc/ctr/xts/cts-aes-neonbs`, `xctr-aes-ce`, plus sha1/sha256/sha512/sha3, hmac, chacha20/xchacha, md5, blake2b, crc32/crc32c.
- **AF_ALG tests: 7/7 PASS**
  - `ecb(aes)` known FIPS-197 AES-256 vector `8ea2b7ca516745bfeafc49904b496089`
  - `cbc(aes)`, `xts(aes)` operations pass
  - `gcm(aes)` AEAD known NIST vector (ciphertext `0388dace60b6a392f328c2b971b2fe78`, tag `ab6e47d42cec13bdf53a67b21257bddf`)
  - `sha256("abc")` = `ba7816bf…f20015ad`
  - `sha1("abc")` = `a9993e36…cd0d89d`
  - `hmac(sha256, "key", "abc")` operation passes
- **dm-crypt / LUKS2:** `cryptsetup 2.8.8` on a 64 MiB loop file, LUKS2, PBKDF2, `aes-xts-plain64`, 512-bit key. Wrote 32 MiB random data through `/dev/mapper/crypttest`: raw backing file differs from plaintext; close/reopen and read back **32 MiB identical**; wrong passphrase rejected (`No key available with this passphrase`). PASS.
- **fscrypt / ext4:** ext4 filesystem with `encrypt` feature, fscrypt policy v2, contents **AES-256-XTS**, filenames **AES-256-CTS**, PAD_32. Wrote nested files; after remount without the key they were inaccessible; re-adding the same raw key reproduced the same key ID and files were readable with matching contents. PASS.
- **Userspace:** OpenSSL **3.5.10**; AES-256-CBC/PBKDF2 encrypt/decrypt roundtrip works; `openssl rand` works. OpenSSL speed (userspace ARMv8 path): AES-256-XTS ≈**1.32 GB/s** at 16 KiB blocks; SHA-256 ≈**896 MB/s**. `keyctl` adds/reads user keys; `/dev/urandom`/getrandom work.
- Installed in live rootfs and staged rootfs: `openssl`, `cryptsetup`, `fscryptctl`, `keyutils` (+ `keyutils-libs`, `cryptsetup-libs`, `device-mapper*`).
- Note: there is **no** `/dev/crypto` (old cryptodev) — kernel crypto is used through AF_ALG, dm-crypt, fscrypt, and kernel TLS/IPsec-style APIs. `/dev/mapper/control` exists.

### Networking / wireless
- **USB gadget:** RNDIS `usb0` (phone `10.0.0.2`), ACM `ttyGS0` (Windows COM16), SSH and serial getty working; RNDIS SSH used for flashing/reinstall.
- **Wi-Fi client:** `wlan0` (Maxwell SCSC), NetworkManager saved `<home-wifi>` profile; 5 GHz, ≈−56 dBm, PHY rate 390–433 Mbps; HTTP downloads 18.8–22.2 MB/s; internet DNS/HTTPS works (apk update fetched 28,528 packages). Wi-Fi SSH works on battery alone.
- **Bluetooth controller:** `hci0` up/running, LE/inquiry scan works; Wi-Fi throughput remained 18.8–22.2 MB/s during Bluetooth scans, 85 scan-log lines, no HCI errors.
- **Wi-Fi AP (partial):** `hostapd`, `hostapd_cli`, `dnsmasq`, `/usr/local/bin/wifi-ap` installed; AP reaches `ENABLED`, WPA2-PSK association completes (4-way handshake M4), test client received DHCP lease `192.168.50.10-100/24`; SAP follows STA channel when `wlan0` is connected and uses 2.4 GHz ch6 when STA is disconnected. **See partial items for IP/NAT limitation.**
- **Wi-Fi P2P (partial):** `wifi-p2p` helper with dedicated `wpa_supplicant` on `p2p0`; `start/stop/status/find/peers/peer/group-add/group-remove` work; peer discovery and autonomous GO (`p2p-p2p0-0`) creation/removal verified. **Cross-device join untested.**

### Logging / diagnostics
- pstore/ramoops mounted at `/sys/fs/pstore`; previous-boot `console-ramoops-0` preserved across warm reboot (tested ~16 KiB log). Not preserved across poweroff (DRAM loses content); `/dev/pmsg0` does not persist (no `pmsg-size`).
- Headless diagnostics over USB/Wi-Fi/COM16; helper binaries `rtc_dump`, `rtcprobe`, `pmicreg`, `memrw`, `wdttool`, `wdtguard`, `cryptotest` built in `tools/`.

---

## 2. Does not work / limitations

- **RTC alarm does not power the board on from hard poweroff.**
  - Test on battery only (`online=0`, `status=Discharging`): alarm armed for `21:23:37 UTC`; phone stayed unreachable past the alarm; it booted only at `21:25:35 UTC` (≈118 s after alarm) after manual Power press. The latched alarm showed up at boot (`rtc-alarm0` count 1), so the PMIC RTC alarm fired, but it does not re-enable the AP from `poweroff -f`. A **manual Power press** is required to boot after poweroff.
- **Deep suspend-to-RAM is not available (v34 has s2idle only).** `CONFIG_SUSPEND=y` enables suspend-to-idle (`freeze`, `s2idle`), which works and wakes on RTC alarm and Power key. However the firmware reports **PSCI v0.1** with no `SYSTEM_SUSPEND` and mainline has no Exynos 7885 platform suspend ops, so `/sys/power/mem_sleep` contains only `[s2idle]`; `mem` aliases to s2idle. True RAM-retention/deep SoC suspend would need vendor firmware/SMC or platform suspend support (not implemented/verified). `CONFIG_HIBERNATION` is not set.
- **Video playback / GPU acceleration: not supported.** Kernel has no DRM, V4L2/media, hardware video codec (MFC), G2D/GPU, or display drivers configured; no `/dev/dri*`, `/dev/video*`, `/dev/media*`, `/dev/v4l*`; no ffmpeg/GStreamer/v4l2-ctl installed. CPU-only software encoding/decoding would be needed if those tools were added, but there is no hardware acceleration.
- **Not ported because the screen is broken / project focuses on headless use:** display, touchscreen, cameras, flashlight/torch (except color LED), audio, haptics, modem, GPS, NFC, sensors, SSP/barometer, OTG. USB `dr_mode = "peripheral"`, no OTG/Type-C role support.
- **Wall DCP fast charging not verified:** only USB SDP charging was tested; battery was ~99–100% during most tests, so high-current charging from a wall DCP (1500 mA input / 1800 mA charge policy) remains untested.
- **No microSD test:** card not available; automount rule is installed (card detect gpa0 7, mounts to `/mnt/sdcard`) but untested.
- **Bluetooth pairing not tested:** no second Bluetooth device; only controller-up, scanning, and Wi-Fi coexistence verified.
- **Wi-Fi AP full IP path not verified:** association + DHCP lease work, but earlier ping from the test client to the AP gateway `192.168.50.1` timed out; NAT/WAN forwarding is not configured. Do not treat the AP as a working router yet.
- **Wi-Fi P2P cross-device join/invitation not tested:** only local discovery and autonomous GO creation/removal verified.
- **Boot-mode recovery drill (recovery/serial boot-menu) skipped** per earlier scope; only headless rootfs reinstall and fsck recovery were exercised.
- **Rootfs tar with crypto packages — reinstall verified:** `tools\reinstall-rootfs.ps1` was run with the current tar (`1be1bfec…3a19`) on 2026-12-25; download SHA matched, p25 was wiped/extracted, phone rebooted to v34, USB + Wi-Fi SSH came up, `openssl 3.5.10`/`cryptsetup 2.8.8`/`fscryptctl`/`keyctl` are present, and `wlan0` reconnected to `<home-wifi>` (`<phone-wifi-ip>`).
- **AF_ALG RNG `stdrng` bind is denied** by the kernel's default `af_alg_restrict` allowlist (RNG AF_ALG is deprecated upstream). This does not affect `/dev/urandom`, getrandom, OpenSSL, dm-crypt, or fscrypt.
- **Hardware crypto engines not enabled/verified:** Exynos SlimSSS/Hash (`CONFIG_CRYPTO_DEV_S5P`/`EXYNOS_HASH`) and Exynos TRNG are not enabled (no verified DT/clocks; no `/dev/hwrng`, `/dev/tee*`, `/dev/vhost*`). Crypto acceleration currently comes from the ARMv8 crypto extensions (AES/PMULL/SHA1/SHA2/CRC32) and optimized crypto code.

---

## 3. Partial / untested summary

| Area | Status |
|---|---|
| Battery-only running, discharge telemetry | ✅ verified (99%, −239…−265 mA, 30–31 °C) |
| USB SDP charging + thermal soak | ✅ verified |
| Wall DCP fast charging | ❌ untested (needs wall charger; battery high) |
| Poweroff on battery | ✅ cuts power and stays off |
| Poweroff with USB/charger connected | ⚠️ auto-powers back on after ~8–14 s (PMIC) |
| RTC alarm while running (IRQ + wakealarm clear) | ✅ verified v33 |
| Suspend-to-idle (`freeze`/`s2idle`) | ✅ verified v34 (`success=3 fail=0`) |
| RTC alarm wake from s2idle (manual + `rtcwake -m freeze -s 10`) | ✅ verified v34 (woke on time, no IRQ storm) |
| Power button wake from s2idle | ✅ verified v34 (resumed after short Power press) |
| Deep suspend-to-RAM (`mem` with platform ops) | ❌ unavailable — PSCI v0.1, no `SYSTEM_SUSPEND`; `mem` aliases to s2idle |
| Connectivity after s2idle resume (Wi-Fi, USB RNDIS/SSH) | ✅ recovers without replug (a few seconds ARP settle) |
| RTC alarm power-on from hard poweroff | ❌ does not power on |
| microSD | ❌ untested (needs card) |
| Bluetooth scan / coexistence | ✅ verified |
| Bluetooth pairing | ❌ untested (needs second device) |
| Wi-Fi STA throughput / internet | ✅ verified |
| Wi-Fi AP association + DHCP | ✅ verified |
| Wi-Fi AP ping/NAT/WAN path | ⚠️ gateway ping timed out; NAT not configured |
| Wi-Fi P2P discovery + GO add/remove | ✅ verified |
| Wi-Fi P2P cross-device join | ❌ untested |
| Crypto: kernel algorithms + AF_ALG | ✅ 7/7 tests pass |
| Crypto: dm-crypt/LUKS2 | ✅ verified round-trip + wrong passphrase rejection |
| Crypto: ext4 fscrypt | ✅ verified v2 AES-256-XTS/CTS lock/unlock |
| Crypto: OpenSSL / keyctl | ✅ verified; ~1.32 GB/s AES-XTS, ~896 MB/s SHA-256 |
| Video / GPU | ❌ not supported in this build |
| Rootfs tar with crypto tools | ✅ reinstall verified end-to-end (COM16 recovery, 2026-12-25) |
| Boot-mode recovery drill | skipped by scope |
| Display, touch, cameras, audio, haptics, modem, GPS, NFC, sensors, SSP/barometer, OTG | not ported (broken screen / out of scope) |

---

## 4. Known boot-image history (latest first)

| Image | Size | SHA256 | Main change |
|---|---:|---|---|
| `boot-jackpot2lte-v35.img` | 13561856 | `eeaef1e98c50c7070955bbf60a2206b0c07bacd9a4e6a5ab6b9e99c4b07433c1` | s2mu004 charger re-asserts BUCK mode on VBUS while charging is disallowed (fixes threshold hold after cable replug); built, hardware verification pending |
| `boot-jackpot2lte-v34.img` | 13561856 | `08dfbe87f2f6b79298895f7333f4b749461d50e880f5f2d1d36313e88d5a4abf` | `CONFIG_SUSPEND=y` + `PM_SLEEP` + `HOTPLUG_CPU` (s2idle; RTC alarm and Power-key wake verified) |
| `boot-jackpot2lte-v33.img` | 13557760 | `91c0340c656fb250c2faf06dba05f615bc8628f87fb6bcbb0b4569e7d1191e46` | RTC alarm IRQ storm fix (mask/stop/clear/unmask RTCA0) |
| `boot-jackpot2lte-v32.img` | 13492224 | `36d5d0e245a558b7d7773cf8a55ccc2d7b08f509171af2eacd2780babc96f281` | Wakeup EINT GIC_SPI 16, RTC RUDR read fix, UDR poll, crypto config; alarm IRQ fired but hung |
| `boot-jackpot2lte-v31.img` | 12865536 | `cbe952543df22527c49de18e189b915991332a4005af1c1bb30a56d976fbbb1b` | UDR polling wait/timeout fix |
| `boot-jackpot2lte-v30.img` | 12865536 | `30a812141878b40cd99a732ea7265f3d33d61c83857476c98956cf8d684fc235` | PMU poweroff at 0x330c |
| `boot-jackpot2lte-v28.img` | 12865536 | `8ef4966c387a345ece894056e1538f402758cafe324207376c646e0085a5c5b3` | Watchdog clock, P2P wiphy deadlock fix, charger shutdown hook |
| `boot-jackpot2lte-v25.img` | 12865536 | `7d846997b3542ca307ebddb79188c78fa700a774ba6f587202a4e13a6f10ad99` | Battery/charger, LED patterns, watchdog, cpuidle |

Kernel repo HEAD: `1f0c135e9 power: supply: s2mu004-charger: reassert BUCK mode while charging is disallowed` (includes GIC_SPI 16 DTS change, RTC UDR/time/alarm fixes and v35 charger fix); previous `28776e506`, `e5db4f746`.
Kernel config saved at `tools/configs/kernel-config-v35` (current; identical to v34; `CONFIG_SUSPEND=y`, `CONFIG_PM_SLEEP=y`, `CONFIG_HOTPLUG_CPU=y`); previous `tools/configs/kernel-config-v34` and `v33`. v35 adds kernel patch `tools/patches/0004-power-supply-s2mu004-charger-reassert-BUCK-mode.patch`; applying `0001..0004` to `19ccdec18` reproduces tree `8229a238…`. The GitHub branches `jackpot2lte-wip` (default) and `master` both point at `1f0c135e9` (`GIC_SPI 16` in `exynos7885.dtsi`, DTB target in Makefile); the compiled DTB hash `14a245be…` matches the DTB embedded in `boot-jackpot2lte-v35.img`, and exact DTS snapshots are in `tools/dts/`.
