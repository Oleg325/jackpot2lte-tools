#!/bin/sh
OUT=/root/s2idle_out.txt
exec > "$OUT" 2>&1
K() { echo "s2idle-test: $*" > /dev/kmsg 2>/dev/null || true; }

echo "start_utc=$(date -u +%Y-%m-%dT%H:%M:%SZ)"
echo "before_state=[$(cat /sys/power/state)] mem_sleep=[$(cat /sys/power/mem_sleep)]"
echo "wakealarm_before=[$(cat /sys/class/rtc/rtc0/wakealarm)]"
A0=$(awk '$0 ~ /rtc-alarm0/ {print $2}' /proc/interrupts | tr -d ' ')
echo "irq_rtc_alarm_before=$A0"
K "armed before: irq=$A0"

echo 0 > /sys/class/rtc/rtc0/wakealarm
NOW=$(date +%s)
TARGET=$((NOW+15))
echo "$TARGET" > /sys/class/rtc/rtc0/wakealarm
echo "alarmed_target=$TARGET now=$NOW wakealarm_armed=[$(cat /sys/class/rtc/rtc0/wakealarm)]"
K "alarm target=$TARGET now=$NOW"

rm -f /tmp/wdt_stop
/tmp/wdtguard 30 90 /tmp/wdt_stop > /tmp/wdtguard.log 2>&1 &
GUARD=$!
sleep 1
sync
T0=$(date +%s)
echo "enter_freeze_utc=$(date -u +%Y-%m-%dT%H:%M:%SZ) t0=$T0"
K "entering freeze t0=$T0"
echo freeze > /sys/power/state 2>/tmp/freeze_err
RC=$?
T1=$(date +%s)
echo "freeze_rc=$RC elapsed_s=$((T1-T0)) t1=$T1 end_utc=$(date -u +%Y-%m-%dT%H:%M:%SZ) freeze_err=$(cat /tmp/freeze_err)"
K "resumed rc=$RC elapsed=$((T1-T0)) t1=$T1"
sync
touch /tmp/wdt_stop
for i in 1 2 3 4 5 6 7 8 9 10; do kill -0 $GUARD 2>/dev/null || break; sleep 1; done
echo "guard_log=[$(tr '\n' '|' < /tmp/wdtguard.log)]"
echo "after_state=[$(cat /sys/power/state)] wakealarm_after=[$(cat /sys/class/rtc/rtc0/wakealarm)]"
echo "irq_rtc_alarm_after=$(awk '$0 ~ /rtc-alarm0/ {print $2}' /proc/interrupts | tr -d ' ')"
echo "suspend_stats_dir=$(ls /sys/power/suspend_stats 2>&1 | tr '\n' ' ')"
for f in /sys/power/suspend_stats/*; do
  [ -f "$f" ] && echo "stat_$(basename $f)=$(cat $f 2>/dev/null | tr '\n' ',')"
done
echo "== wakeup class =="
for w in /sys/class/wakeup/*; do [ -e "$w/name" ] || continue; printf '%s name=%s wakeup_count=%s active_count=%s\n' "$(basename $w)" "$(cat $w/name 2>/dev/null)" "$(cat $w/wakeup_count 2>/dev/null)" "$(cat $w/active_count 2>/dev/null)"; done
echo "== dmesg suspend/rtc =="
dmesg | grep -iE 's2idle-test|suspend|PM:|s2idle|rtc|wakeup|watchdog' | tail -60
sync
echo DONE
