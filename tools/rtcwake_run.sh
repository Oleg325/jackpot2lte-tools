#!/bin/sh
OUT=/root/rtcwake_out.txt
exec > "$OUT" 2>&1
K() { echo "rtcwake-test: $*" > /dev/kmsg 2>/dev/null || true; }
echo "start_utc=$(date -u +%Y-%m-%dT%H:%M:%SZ)"
echo "state=[$(cat /sys/power/state)] mem_sleep=[$(cat /sys/power/mem_sleep)]"
echo "wakealarm_before=[$(cat /sys/class/rtc/rtc0/wakealarm)]"

rm -f /tmp/wdt_stop
/tmp/wdtguard 30 90 /tmp/wdt_stop > /tmp/wdtguard.log 2>&1 &
G=$!
sleep 1
sync
T0=$(date +%s)
echo "rtcwake_start_utc=$(date -u +%Y-%m-%dT%H:%M:%SZ) t0=$T0"
K "rtcwake start t0=$T0"
rtcwake -u -d rtc0 -m freeze -s 10 -v
RC=$?
T1=$(date +%s)
echo "rtcwake_rc=$RC elapsed_s=$((T1-T0)) t1=$T1 end_utc=$(date -u +%Y-%m-%dT%H:%M:%SZ)"
K "rtcwake returned rc=$RC elapsed=$((T1-T0))"
touch /tmp/wdt_stop
for i in 1 2 3 4 5 6 7 8 9 10; do kill -0 $G 2>/dev/null || break; sleep 1; done
echo "guard_log=[$(tr '\n' '|' < /tmp/wdtguard.log)]"
echo "wakealarm_after=[$(cat /sys/class/rtc/rtc0/wakealarm)]"
for f in success fail; do [ -r /sys/power/suspend_stats/$f ] && echo "stats_$f=$(cat /sys/power/suspend_stats/$f)"; done
dmesg | grep -iE 'rtcwake-test|PM: suspend|suspend exit|s2idle' | tail -15
sync
echo DONE
