#!/usr/bin/env bash
# O încercare întreagă: scrie zonele, pornește Android 17, așteaptă rezultatul.
# Dacă panoul revine în Android 8.1, salvează jurnalele în out/incercare-<ora>/.
set -uo pipefail
export MSYS_NO_PATHCONV=1
cd "$(dirname "${BASH_SOURCE[0]}")"
. ./config.sh   # valorile tale: vezi config.example.env
S=$NSPANEL_SERIAL
sh_() { timeout 8 adb -s $S shell "$@" </dev/null 2>/dev/null | tr -d '\r'; }
set -o pipefail
bash proba.sh scrie 2>&1 | grep -vE "records|linia de" || exit 1
bash proba.sh porneste || exit 1
start=$(date +%s)
echo "$(date +%H:%M:%S) pornit"
sleep 25
while [ $(($(date +%s) - start)) -lt 1200 ]; do
	r=$(sh_ "getprop ro.build.version.release; getprop sys.boot_completed" | tr '\n' ' ')
	[ -n "$r" ] && [ "$r" != "${last:-}" ] && echo "$(date +%H:%M:%S) după $(($(date +%s) - start)) s: Android $r" && last=$r
	case "$r" in
	"17 1 ") echo "ANDROID 17 PORNIT"; exit 0 ;;
	"8.1.0 1 ")
		d=out/incercare-$(date +%H%M%S)
		mkdir -p "$d"
		adb -s $S root >/dev/null; sleep 3; timeout 20 adb -s $S wait-for-device
		for f in console-ramoops-0 pmsg-ramoops-0 dmesg-ramoops-0.enc.z; do
			adb -s $S pull /sys/fs/pstore/$f "$d/" >/dev/null 2>&1
		done
		[ -f "$d/dmesg-ramoops-0.enc.z" ] && py -I citeste-jurnal.py "$d/dmesg-ramoops-0.enc.z" "$d/eroare-fatala.txt"
		for i in 1 2 3 4 5 6 7 8 9 10; do bash proba.sh jurnal >"$d/incarcator.txt" 2>&1 && break; sleep 4; done
		echo "REVENIT la Android 8.1; jurnale în $d"
		grep -aoE "Linux version [^ ]+" "$d/console-ramoops-0" | tail -1
		exit 3 ;;
	esac
	sleep 3
done
echo "niciun răspuns în 20 de minute"
exit 4
