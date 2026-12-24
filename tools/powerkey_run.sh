#!/bin/sh
OUT=/root/powerkey_out.txt
exec > "$OUT" 2>&1
K() { echo "powerkey-test: $*" > /dev/kmsg 2>/dev/null || true; }
echo "start_utc=$(date -u +%Y-%m-%dT%H:%M:%SZ)"
echo "wakealarm_before=[$(cat /sys/class/rtc/rtc0/wakealarm)]"
echo "state=[$(cat /sys/power/state)] mem_sleep=[$(cat /sys/power/mem_sleep)]"

rm -f /tmp/wdt_stop
/tmp/wdtguard 120 240 /tmp/wdt_stop > /tmp/wdtguard.log 2>&1 &
G=$!
sleep 1
sync
T0=$(date +%s)
echo "enter_freeze_utc=$(date -u +%Y-%m-%dT%H:%M:%SZ) t0=$T0"
K "entering freeze (no alarm; waiting for Power key) t0=$T0"
echo freeze > /sys/power/state 2>/tmp/freeze_err
RC=$?
T1=$(date +%s)
echo "freeze_rc=$RC elapsed_s=$((T1-T0)) t1=$T1 end_utc=$(date -u +%Y-%m-%dT%H:%M:%SZ) freeze_err=$(cat /tmp/freeze_err)"
K "resumed rc=$RC elapsed=$((T1-T0))"
touch /tmp/wdt_stop
for i in 1 2 3 4 5 6 7 8 9 10; do kill -0 $G 2>/dev/null || break; sleep 1; done
echo "guard_log=[$(tr '\n' '|' < /tmp/wdtguard.log)]"
echo "suspend_success=$(cat /sys/power/suspend_stats/success) fail=$(cat /sys/power/suspend_stats/fail)"
for w in /sys/class/wakeup/*; do [ -e "$w/name" ] || continue; n=$(cat "$w/name"); case "$n" in *gpio*|*rtc*) echo "wake $n active_count=$(cat $w/active_count) event_count=$(cat $w/event_count 2>/dev/null)";; esac; done
echo "== dmesg =="
dmesg | grep -iE 'powerkey-test|PM: suspend|suspend exit|s2idle|wake enabled|gpio-keys' | tail -25
sync
echo DONE
