#!/usr/bin/env bash
# Din Android 8.1: pornește Android 17 (proba.sh reia), pune stările de repaus cerute
# și rulează placa-video.sh. Scrie recovery și misc: MYLAN_ACORD=da.
#   porneste-proba.sh <toate|usor|nucleu|comun> <MHz|liber> [minute]
set -uo pipefail
export MSYS_NO_PATHCONV=1
cd "$(dirname "${BASH_SOURCE[0]}")"
. ./config.sh   # valorile tale: vezi config.example.env
S=$NSPANEL_SERIAL
[ "${MYLAN_ACORD:-}" = da ] || { echo "cere întâi acordul utilizatorului, apoi MYLAN_ACORD=da"; exit 1; }
[ $# -ge 2 ] || { sed -n '2,4p' "$0"; exit 2; }
bash proba.sh reia 2>&1 | cut -c1-120 | grep -v records
[ "${PIPESTATUS[0]}" = 0 ] || exit 9
ver() { timeout 5 adb -s $S shell "$1" </dev/null 2>/dev/null | tr -d '\r\n'; }
t=$(date +%s)
while [ $(($(date +%s) - t)) -lt 150 ]; do [ "$(ver 'getprop ro.build.version.release')" = 17 ] && break; sleep 1; done
adb -s $S root >/dev/null; sleep 2; timeout 20 adb -s $S wait-for-device
bash stari-repaus.sh "$1" || exit 1
while [ $(($(date +%s) - t)) -lt 200 ]; do [ "$(ver 'getprop sys.boot_completed')" = 1 ] && break; sleep 2; done
sleep 20
bash placa-video.sh "$2" "${3:-45}"
c=$?
bash stari-repaus.sh masoara
exit $c
