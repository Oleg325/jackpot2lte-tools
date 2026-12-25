#!/bin/bash
# Reconstruct the jackpot2lte v35 kernel + uniLoader sources from upstream git
# and the exported patches in tools/patches/.
#
# Kernel base: torvalds/linux commit 19ccdec18
#   + patches/0001, 0002, 0003, 0004 -> source tree 8229a238f7ffc86871d95302e7ffb7cca6f8fe8a
#     (same content as branch jackpot2lte-wip at 1f0c135e9; commit id differs
#      because the patch author header was sanitized)
#   + tools/configs/kernel-config-v35 -> Image + exynos7885-jackpot2lte.dtb
# uniLoader base: ivoszbg/uniLoader commit ebfce2a
#   + patches/0001-board-samsung-add-Galaxy-A8-2018-jackpot2lte-support.patch
#
# Usage: bash tools/rebuild-from-patches.sh [workdir] [jobs]
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
PATCHES="$HERE/patches"
CFG="$HERE/configs/kernel-config-v35"
WD="${1:-$HOME/jackpot2lte-src}"
JOBS="${2:-$(nproc)}"
EXPECTED_TREE="8229a238f7ffc86871d95302e7ffb7cca6f8fe8a"
EXPECTED_DTB_SHA256="14a245beb8d958b5da26bf9e2268bdc4b0a25d903970a289cb930fce30932f38"

mkdir -p "$WD"
KERNEL="$WD/linux"
UNI="$WD/uniLoader"

if [ ! -e "$KERNEL/.git" ]; then
	git clone https://github.com/torvalds/linux.git "$KERNEL"
fi
cd "$KERNEL"
if [ -n "$(git status --porcelain)" ]; then
	echo "error: $KERNEL has local changes; use a clean workdir" >&2
	exit 1
fi
git checkout --detach 19ccdec18fd37b0d8444f1eccf231f2e344450a2
git -c user.name="${GIT_COMMITTER_NAME:-jackpot2lte}" \
    -c user.email="${GIT_COMMITTER_EMAIL:-jackpot2lte@localhost}" \
    am "$PATCHES/0001-arm64-exynos7885-add-Samsung-Galaxy-A8-2018-jackpot2.patch" \
       "$PATCHES/0002-arm64-exynos7885-jackpot2lte-battery-charger-LED-pat.patch" \
       "$PATCHES/0003-rtc-s5m-fix-S2MPU08-RTC-time-and-alarm-handling.patch" \
       "$PATCHES/0004-power-supply-s2mu004-charger-reassert-BUCK-mode.patch"

TREE="$(git rev-parse 'HEAD^{tree}')"
if [ "$TREE" != "$EXPECTED_TREE" ]; then
	echo "error: patched source tree $TREE does not match expected $EXPECTED_TREE" >&2
	exit 1
fi
echo "Patched kernel source tree matches v35: $TREE (commit $(git rev-parse --short HEAD))"

cp "$CFG" .config
make ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- olddefconfig
if ! cmp -s .config "$CFG"; then
	echo "error: olddefconfig changed the supplied v35 config; refusing to build a different configuration" >&2
	exit 1
fi
make ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- -j"$JOBS" Image dtbs

DTB="arch/arm64/boot/dts/exynos/exynos7885-jackpot2lte.dtb"
DTB_SHA="$(sha256sum "$DTB" | cut -d' ' -f1)"
echo "DTB: $DTB"
echo "DTB sha256: $DTB_SHA (expected $EXPECTED_DTB_SHA256)"
if [ "$DTB_SHA" != "$EXPECTED_DTB_SHA256" ]; then
	echo "warning: DTB hash differs from the v35 boot image DTB" >&2
fi

if [ ! -e "$UNI/.git" ]; then
	git clone https://github.com/ivoszbg/uniLoader.git "$UNI"
fi
cd "$UNI"
if [ -n "$(git status --porcelain)" ]; then
	echo "error: $UNI has local changes; use a clean workdir" >&2
	exit 1
fi
git checkout --detach ebfce2a
git -c user.name="${GIT_COMMITTER_NAME:-jackpot2lte}" \
    -c user.email="${GIT_COMMITTER_EMAIL:-jackpot2lte@localhost}" \
    am "$PATCHES/0001-board-samsung-add-Galaxy-A8-2018-jackpot2lte-support.patch"

echo "Done:"
echo "  kernel:   $KERNEL (tree $EXPECTED_TREE, HEAD $(git -C "$KERNEL" rev-parse --short HEAD))"
echo "  Image:    $KERNEL/arch/arm64/boot/Image"
echo "  DTB:      $KERNEL/$DTB"
echo "  uniLoader: $UNI (HEAD $(git -C "$UNI" rev-parse --short HEAD))"
