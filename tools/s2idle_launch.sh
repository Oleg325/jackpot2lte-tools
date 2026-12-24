#!/bin/sh
rm -f /root/s2idle_out.txt /tmp/freeze_err /tmp/wdt_stop /tmp/wdtguard /tmp/s2idle_run.sh
HOST="${JP_HTTP_HOST:?set JP_HTTP_HOST to the WSL host IP}"
echo "fetching helper and test script from WSL HTTP server at $HOST:8082"
wget -T 15 -q -O /tmp/wdtguard http://$HOST:8082/tools/wdtguard || { echo WDTGUARD_FETCH_FAIL; exit 1; }
wget -T 15 -q -O /tmp/s2idle_run.sh http://$HOST:8082/tools/s2idle_run.sh || { echo SCRIPT_FETCH_FAIL; exit 1; }
chmod +x /tmp/wdtguard
sync
# detach so SSH connection teardown cannot signal the test
setsid sh /tmp/s2idle_run.sh < /dev/null > /dev/null 2>&1 &
sleep 1
echo LAUNCHED pid=$!
