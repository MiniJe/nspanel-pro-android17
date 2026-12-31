#!/usr/bin/env bash
# Așteaptă până când panoul răspunde din nou prin adb cu sistemul pornit complet
# și spune ce sistem a pornit. Nu scrie nimic.  asteapta-pornirea.sh [secunde]
. "$(dirname "${BASH_SOURCE[0]}")/config.sh"   # valorile tale: vezi config.example.env
SERIAL=$NSPANEL_SERIAL
limita=${1:-240}
start=$(date +%s)
while :; do
	trecut=$(($(date +%s) - start))
	if [ "$(adb -s $SERIAL get-state 2>/dev/null | tr -d '\r')" = device ]; then
		v=$(adb -s $SERIAL shell getprop ro.build.version.release </dev/null 2>/dev/null | tr -d '\r')
		b=$(adb -s $SERIAL shell getprop sys.boot_completed </dev/null 2>/dev/null | tr -d '\r')
		if [ "$b" = 1 ]; then
			echo "după $trecut s: Android $v, pornit complet (de $(adb -s $SERIAL shell 'cut -d. -f1 /proc/uptime' </dev/null | tr -d '\r') s)"
			exit 0
		fi
	fi
	[ $trecut -lt "$limita" ] || { echo "după $trecut s: panoul nu a pornit complet"; exit 4; }
	sleep 3
done
