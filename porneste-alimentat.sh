#!/usr/bin/env bash
# Din Android 8.1: pornește Android 17 (proba.sh reia), ține domeniul plăcii video
# mereu alimentat cât mai devreme, apoi rulează placa-video.sh <MHz> <minute>.
# Scrie recovery și misc: MYLAN_ACORD=da.
set -uo pipefail
export MSYS_NO_PATHCONV=1
cd "$(dirname "${BASH_SOURCE[0]}")"
. ./config.sh   # valorile tale: vezi config.example.env
S=$NSPANEL_SERIAL
PW=/sys/devices/platform/ff400000.gpu/power
[ "${MYLAN_ACORD:-}" = da ] || { echo "cere întâi acordul utilizatorului, apoi MYLAN_ACORD=da"; exit 1; }
bash proba.sh reia 2>&1 | cut -c1-120 | grep -v records
[ "${PIPESTATUS[0]}" = 0 ] || exit 9
ver() { timeout 5 adb -s $S shell "$1" </dev/null 2>/dev/null | tr -d '\r\n'; }
t=$(date +%s)
while [ $(($(date +%s) - t)) -lt 150 ]; do [ "$(ver 'getprop ro.build.version.release')" = 17 ] && break; sleep 1; done
adb -s $S root >/dev/null; sleep 2; timeout 20 adb -s $S wait-for-device
ver "echo on >$PW/control" >/dev/null
echo "$(date +%T) alimentare fixată la $(ver "cut -d. -f1 /proc/uptime") s de la pornire: $(ver "cat $PW/control") $(ver "cat $PW/runtime_status"); oprită până atunci $(ver "cat $PW/runtime_suspended_time") ms"
while [ $(($(date +%s) - t)) -lt 200 ]; do [ "$(ver 'getprop sys.boot_completed')" = 1 ] && break; sleep 2; done
sleep 20
ALIMENTAT=da bash placa-video.sh "${1:-400}" "${2:-45}"
