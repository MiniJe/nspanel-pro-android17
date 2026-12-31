#!/usr/bin/env bash
# Aceleași condiții înaintea fiecărei probe stres.sh: dashboardul pe ecran și
# repausul comun al nucleelor oprit (doar până la repornire; CLUSTER_OPRIT=0 îl lasă).
set -uo pipefail
export MSYS_NO_PATHCONV=1
. "$(dirname "${BASH_SOURCE[0]}")/config.sh"   # valorile tale: vezi config.example.env
S=$NSPANEL_SERIAL
: "${NSPANEL_DASHBOARD_URL:?pune NSPANEL_DASHBOARD_URL în config.env}"
timeout 40 adb -s $S shell "CLUSTER_OPRIT=${CLUSTER_OPRIT:-1}; URL='$NSPANEL_DASHBOARD_URL';"'for s in /sys/devices/system/cpu/cpu[0-3]/cpuidle/state2; do echo ${CLUSTER_OPRIT:-1} >$s/disable; done
cat /sys/devices/system/cpu/cpu[0-3]/cpuidle/state2/disable | tr -d "\n"; echo
am start -a android.intent.action.VIEW -d "$URL" -n de.ozerov.fully/.MainActivity >/dev/null 2>&1; sleep 20
dumpsys activity activities 2>/dev/null | grep -m1 topResumedActivity; cat /sys/class/net/wlan0/operstate; grep MemAvailable /proc/meminfo'
