#!/bin/bash
# Pack kernel Image + jackpot2lte DTB + initramfs + uniLoader into an Android
# boot image v1 for the Samsung Galaxy A8+ 2018 (jackpot2lte).
# Usage (inside WSL distro jackpot2lte): bash tools/jp-pack.sh v23
set -eo pipefail
VER="${1:-v23}"
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
OUT_DIR="${JACKPOT_DIR:-$(cd "$SCRIPT_DIR/.." && pwd)}"

cp "$SCRIPT_DIR/jp-init-rootfs.sh" ~/initramfs-v4/init
chmod 755 ~/initramfs-v4/init
cd ~/initramfs-v4
find . -print0 | cpio --null -o -H newc -R 0:0 2>/dev/null | gzip -9 > "$HOME/initramfs-min.cpio.gz"
ls -l "$HOME/initramfs-min.cpio.gz"

cd ~/uniLoader
cp ~/linux/arch/arm64/boot/Image blob/Image
cp ~/linux/arch/arm64/boot/dts/exynos/exynos7885-jackpot2lte.dtb blob/dtb
cp ~/initramfs-min.cpio.gz blob/ramdisk
make clean >/dev/null 2>&1 || true
make ARCH=aarch64 CROSS_COMPILE=aarch64-linux-gnu- -j8 2>&1 | tail -3
cd ~
cp uniLoader/uniLoader uniLoader-jackpot2lte
python3 mkbootimg-src/mkbootimg.py --header_version 1 --kernel uniLoader-jackpot2lte --ramdisk empty_ramdisk \
  --pagesize 0x00000800 --base 0x00000000 \
  --kernel_offset 0x10008000 --ramdisk_offset 0x11000000 \
  --second_offset 0x10f00000 --tags_offset 0x10000100 \
  --os_version 11.0.0 --os_patch_level 2023-01 \
  --out "boot-jackpot2lte-${VER}.img"
sz=$(stat -c%s "boot-jackpot2lte-${VER}.img")
echo "boot ${VER} size: $sz limit 33554432"
[ "$sz" -le 33554432 ] || { echo TOO BIG; exit 1; }
sha256sum "boot-jackpot2lte-${VER}.img"
cp "boot-jackpot2lte-${VER}.img" "$OUT_DIR/boot-jackpot2lte-${VER}.img"
ls -l "$OUT_DIR/boot-jackpot2lte-${VER}.img"
