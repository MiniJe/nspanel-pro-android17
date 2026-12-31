#!/usr/bin/env bash
# Din Android 8.1: pornește Android 17 (proba.sh reia), limitează placa video la
# 200 MHz cât mai devreme, deschide dashboardul și îl urmărește [minute] (480).
# Scrie recovery și misc, deci cere acordul utilizatorului: MYLAN_ACORD=da.
set -uo pipefail
export MSYS_NO_PATHCONV=1
cd "$(dirname "${BASH_SOURCE[0]}")"
. ./config.sh   # valorile tale: vezi config.example.env
S=$NSPANEL_SERIAL
G=/sys/class/devfreq/ff400000.gpu
[ "${MYLAN_ACORD:-}" = da ] || { echo "cere întâi acordul utilizatorului, apoi MYLAN_ACORD=da"; exit 1; }
bash proba.sh reia 2>&1 | cut -c1-120 | grep -v records
[ "${PIPESTATUS[0]}" = 0 ] || exit 9
ver() { timeout 5 adb -s $S shell "$1" </dev/null 2>/dev/null | tr -d '\r\n'; }
# Limita se pune imediat ce răspunde adb, înainte de sfârșitul pornirii.
t=$(date +%s)
while [ $(($(date +%s) - t)) -lt 150 ]; do [ "$(ver 'getprop ro.build.version.release')" = 17 ] && break; sleep 1; done
adb -s $S root >/dev/null; sleep 2; timeout 20 adb -s $S wait-for-device
ver "echo 200000000 >$G/max_freq" >/dev/null
echo "$(date +%T) limita pusă la $(ver "cut -d. -f1 /proc/uptime") s de la pornire: $(ver "cat $G/max_freq"); până atunci: $(timeout 5 adb -s $S shell "cat $G/trans_stat" </dev/null | tr -d '\r' | grep -E '00000:' | tr -s ' ' | tr '\n' '|')"
while [ $(($(date +%s) - t)) -lt 200 ]; do [ "$(ver 'getprop sys.boot_completed')" = 1 ] && break; sleep 2; done
sleep 15
CLUSTER_OPRIT=0 bash pregateste-stres.sh
GPU_MHZ=200 bash urmareste.sh "${1:-480}"
