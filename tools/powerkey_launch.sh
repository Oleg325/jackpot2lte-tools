#!/bin/sh
HOST="${JP_HTTP_HOST:?set JP_HTTP_HOST to the WSL host IP}"
rm -f /root/powerkey_out.txt /tmp/wdt_stop /tmp/wdtguard /tmp/powerkey_run.sh
wget -T 15 -q -O /tmp/wdtguard http://$HOST:8082/tools/wdtguard || { echo WDTGUARD_FETCH_FAIL; exit 1; }
wget -T 15 -q -O /tmp/powerkey_run.sh http://$HOST:8082/tools/powerkey_run.sh || { echo SCRIPT_FETCH_FAIL; exit 1; }
chmod +x /tmp/wdtguard
sync
setsid sh /tmp/powerkey_run.sh < /dev/null > /dev/null 2>&1 &
sleep 1
echo LAUNCHED pid=$! utc=$(date -u +%Y-%m-%dT%H:%M:%SZ)
