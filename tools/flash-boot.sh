#!/bin/bash
# Flash a boot image to /dev/mmcblk0p12 from the running mainline system.
# Runs inside WSL distro jackpot2lte; the image must be reachable over HTTP
# from the phone via the USB RNDIS host at 10.0.0.1.
# Usage: flash-boot.sh <image-name-or-path> [ssh-host] [http-port]
set -euo pipefail
IMG="${1:?usage: flash-boot.sh <image-name-or-path> [ssh-host] [http-port]}"
HOST="${2:-10.0.0.2}"
PORT="${3:-8000}"
ROOT="${JACKPOT_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
PASS="${JP_PASSWORD:?set JP_PASSWORD to the device root password}"

if [ -f "$IMG" ]; then
  ABS="$(readlink -f "$IMG")"
  NAME="$(basename "$ABS")"
  if [ "$(dirname "$ABS")" != "$ROOT" ]; then
    cp "$ABS" "$ROOT/$NAME"
  fi
else
  NAME="$IMG"
fi
LOCAL="$ROOT/$NAME"
[ -f "$LOCAL" ] || { echo "missing image: $LOCAL" >&2; exit 1; }
SIZE="$(stat -c%s "$LOCAL")"
SHA="$(sha256sum "$LOCAL" | awk '{print $1}')"
[ "$SIZE" -le 33554432 ] || { echo "image larger than 32 MiB BOOT partition" >&2; exit 1; }

ASK="$(mktemp)"
trap 'rm -f "$ASK"' EXIT
printf '#!/bin/sh\necho %s\n' "$PASS" > "$ASK"
chmod 700 "$ASK"
remote() {
  SSH_ASKPASS="$ASK" SSH_ASKPASS_REQUIRE=force DISPLAY=:0 setsid -w ssh \
    -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR \
    -o PreferredAuthentications=password -o PubkeyAuthentication=no \
    "root@$HOST" "$@"
}

echo "image: $NAME size=$SIZE sha256=$SHA host=$HOST port=$PORT"
remote "wget -q -O /tmp/boot.img http://10.0.0.1:${PORT}/${NAME} && [ \"\$(wc -c < /tmp/boot.img)\" -eq ${SIZE} ] && [ \"\$(sha256sum /tmp/boot.img | cut -d' ' -f1)\" = ${SHA} ]"
echo "downloaded + sha256 verified; writing /dev/mmcblk0p12"
remote "dd if=/tmp/boot.img of=/dev/mmcblk0p12 bs=1048576 conv=fsync 2>/dev/null; sync; [ \"\$(head -c ${SIZE} /dev/mmcblk0p12 | sha256sum | cut -d' ' -f1)\" = ${SHA} ]"
echo "readback sha256 verified; rebooting"
remote "sync; /usr/local/bin/reboot-mode normal" 2>/dev/null || true
for i in $(seq 1 60); do
  sleep 2
  if timeout 4 bash -c "SSH_ASKPASS='$ASK' SSH_ASKPASS_REQUIRE=force DISPLAY=:0 setsid -w ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR -o PreferredAuthentications=password -o PubkeyAuthentication=no root@$HOST uname -a" 2>/dev/null; then
    echo "phone back up after $((i*2))s"
    exit 0
  fi
done
echo "phone did not answer SSH within 120s; check serial console (COM16)" >&2
exit 1
