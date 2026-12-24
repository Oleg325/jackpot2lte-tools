#!/bin/sh
export PATH=/sbin:/bin:/usr/sbin:/usr/bin
/bin/busybox --install -s /bin 2>/dev/null || true
mkdir -p /proc /sys /dev /tmp /mnt /newroot /dev/pts
mount -t proc proc /proc
mount -t sysfs sysfs /sys
mount -t devtmpfs devtmpfs /dev 2>/dev/null || true
mount -t devpts devpts /dev/pts 2>/dev/null || true
mount -t debugfs debugfs /sys/kernel/debug 2>/dev/null || true
mount -t configfs none /sys/kernel/config 2>/dev/null || true
mount -t tmpfs tmpfs /tmp 2>/dev/null || true

say() {
  echo "<6>init: $*" > /dev/kmsg 2>/dev/null || true
  [ -c /dev/ttyGS0 ] && echo "init: $*" > /dev/ttyGS0 2>/dev/null || true
}

# --- Composite gadget: RNDIS first (Windows 11 Code 10 if ACM is first) + ACM serial ---
G=/sys/kernel/config/usb_gadget/g1
if [ -d /sys/kernel/config/usb_gadget ] && [ -e /sys/class/udc/13600000.usb ]; then
  mkdir -p "$G"
  echo 0x0525 > "$G/idVendor"
  echo 0xa4a7 > "$G/idProduct"
  echo 0x0100 > "$G/bcdDevice"
  echo 0x0200 > "$G/bcdUSB"
  mkdir -p "$G/strings/0x409"
  echo "jackpot2lte" > "$G/strings/0x409/serialnumber"
  echo "Samsung" > "$G/strings/0x409/manufacturer"
  echo "jackpot2lte composite" > "$G/strings/0x409/product"
  mkdir -p "$G/configs/c.1/strings/0x409"
  echo "acm+rndis" > "$G/configs/c.1/strings/0x409/configuration"
  echo 250 > "$G/configs/c.1/MaxPower"
  mkdir -p "$G/functions/acm.usb0"
  mkdir -p "$G/functions/rndis.usb0"
  echo "RNDIS" > "$G/functions/rndis.usb0/os_desc/interface.rndis/compatible_id" 2>/dev/null || true
  echo "5162001" > "$G/functions/rndis.usb0/os_desc/interface.rndis/sub_compatible_id" 2>/dev/null || true
  echo "02:1a:2b:3c:4d:01" > "$G/functions/rndis.usb0/host_addr" 2>/dev/null || true
  echo "02:1a:2b:3c:4d:02" > "$G/functions/rndis.usb0/dev_addr" 2>/dev/null || true
  mkdir -p "$G/os_desc"
  echo 1 > "$G/os_desc/use"
  echo 0xcd > "$G/os_desc/b_vendor_code"
  echo "MSFT100" > "$G/os_desc/qw_sign"
  cd "$G"
  ln -s functions/rndis.usb0 configs/c.1/rndis.usb0 2>/dev/null || true
  ln -s functions/acm.usb0 configs/c.1/acm.usb0 2>/dev/null || true
  ln -s configs/c.1 os_desc/ 2>/dev/null || true
  echo "13600000.usb" > "$G/UDC" 2>/dev/null || true
fi

# --- USB network: phone 10.0.0.2, serves DHCP to the Windows host ---
for i in 1 2 3 4 5 6 7 8 9 10; do
  [ -d /sys/class/net/usb0 ] && break
  sleep 0.1
done
ip link set usb0 up 2>/dev/null || true
ip addr replace 10.0.0.2/24 dev usb0 2>/dev/null || true
/bin/usb-dhcpd >/dev/null 2>&1 &

shell_loop() {
  (
    while true; do
      if [ -c /dev/ttyGS0 ]; then
        say "starting shell on ttyGS0"
        sh -i </dev/ttyGS0 >/dev/ttyGS0 2>&1
        sleep 1
      else
        sleep 0.2
      fi
    done
  ) &
}

# --- Find the root filesystem on USERDATA (p25) ---
RECOVERY=0
REASON=""
ROOTDEV=/dev/mmcblk0p25
wait_i=0
while [ ! -b "$ROOTDEV" ] && [ "$wait_i" -lt 150 ]; do
  sleep 0.1
  wait_i=$((wait_i + 1))
done
if mount -t ext4 -o rw,noatime "$ROOTDEV" /newroot 2>/dev/null; then
  if [ -e /newroot/.recovery ]; then
    RECOVERY=1
    REASON="recovery marker /.recovery present"
  elif [ ! -x /newroot/sbin/init ]; then
    RECOVERY=1
    REASON="no executable /sbin/init on $ROOTDEV"
  fi
else
  RECOVERY=1
  REASON="cannot mount /dev/mmcblk0p25"
fi

if [ "$RECOVERY" = "1" ]; then
  say "RECOVERY: $REASON"
  echo "init: RECOVERY mode: $REASON" > /dev/ttyGS0 2>/dev/null || true
  echo "init: rootfs (p25) mounted at /newroot; RNDIS 10.0.0.2 ready; HTTP fetch with wget http://10.0.0.1:8000/..." > /dev/ttyGS0 2>/dev/null || true
  shell_loop
  while true; do sleep 3600; done
fi

# --- Normal boot: mount vendor/efs inside new root, move mounts, switch_root ---
mkdir -p /newroot/vendor /newroot/efs /newroot/proc /newroot/sys /newroot/dev /newroot/tmp
mount -t ext4 -o ro /dev/mmcblk0p21 /newroot/vendor 2>/dev/null || true
mount -t ext4 -o ro /dev/mmcblk0p3 /newroot/efs 2>/dev/null || true

# stop initramfs DHCP server; rootfs device-setup starts its own from /usr/local/bin
kill $(pidof usb-dhcpd) 2>/dev/null || true
umount /tmp 2>/dev/null || true
mount --move /proc /newroot/proc
mount --move /sys /newroot/sys
mount --move /dev /newroot/dev
say "switching root to /dev/mmcblk0p25"
exec switch_root /newroot /sbin/init
# if switch_root fails, fall back to recovery shell
say "switch_root FAILED: $?"
shell_loop
while true; do sleep 3600; done
