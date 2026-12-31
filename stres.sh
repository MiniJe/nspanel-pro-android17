#!/usr/bin/env bash
# Solicită memoria panoului și caută date stricate, cu stressapptest.
#
#   stres.sh [minute]     implicit 10; merge pe Android 17 și pe 8.1
#
# TEST=repaus rulează în loc stres/repaus.c: nucleele trec de mii de ori pe secundă
# prin repaus și trezire, cu dashboardul pornit.
#
# Cere `adb root`. Programul stă în /dev, adică în RAM: nu scrie nimic în memoria
# panoului și dispare la repornire. Se oprește singur la 88 °C (TMAX, în grade).
# Scrie în out/stres-<ora>/: stres.txt (programul), masuratori.csv (la 10 s),
# kernel.txt. Ieșire: 0 = fără erori, 2 = date stricate, 3 = a repornit,
# 4 = nu mai răspunde, 5 = prea cald, 1 = proba nu a rulat.
set -uo pipefail
export MSYS_NO_PATHCONV=1
cd "$(dirname "${BASH_SOURCE[0]}")"
. ./config.sh   # valorile tale: vezi config.example.env
S=$NSPANEL_SERIAL
MIN=${1:-10}
TMAX=${TMAX:-88}
PAS=${PAS:-10}
BIN=stressapptest
[ "${TEST:-}" = repaus ] && BIN=repaus
P=/dev/$BIN
D=out/${TEST:-stres}-$(date +%Y%m%d-%H%M%S)
sh_() { timeout 15 adb -s $S shell "$@" </dev/null 2>/dev/null | tr -d '\r'; }

[ -f out/$BIN ] || { echo "lipsește out/$BIN: rulează stres/build.sh"; exit 1; }
BOOT=$(sh_ cat /proc/sys/kernel/random/boot_id)
[ -n "$BOOT" ] || { echo "panoul nu răspunde"; exit 4; }
[ "$(sh_ id -u)" = 0 ] || { echo "cere întâi: adb -s $S root"; exit 1; }
VER=$(sh_ getprop ro.build.version.release)
AVAIL=$(($(sh_ 'grep MemAvailable /proc/meminfo' | tr -dc 0-9) / 1024))
MB=$((AVAIL * 55 / 100))
[ $MB -ge 100 ] || { echo "prea puțină memorie liberă: $AVAIL MB"; exit 1; }
# Android 17: viteza pusă la pornire. Android 8.1: viteza de moment.
DDR='cat /sys/module/px30_dram_rate/parameters/rate_mhz 2>/dev/null || cat /sys/class/devfreq/dmc/cur_freq'
VDD='for r in /sys/class/regulator/regulator.*; do case "$(cat $r/name)" in vdd_log|vdd_logic) cat $r/microvolts;; esac; done'

CMD="$P -s $((MIN * 60)) -M $MB -m 4 -i 2 -c 2 -W --printsec 30"
[ $BIN = repaus ] && CMD="$P $((MIN * 60))"
# Intrările în fiecare stare de repaus, adunate pe nuclee, și ce e oprit.
IDLE='for i in 0 1 2; do s=0; for c in /sys/devices/system/cpu/cpu[0-3]/cpuidle/state$i; do s=$((s + $(cat $c/usage))); done; echo "$(cat $c/name)=$s oprit=$(cat $c/disable);"; done'

mkdir -p "$D"
adb -s $S push out/$BIN $P >/dev/null 2>&1 && sh_ chmod 755 $P
[ "$(sh_ sha256sum $P | cut -d' ' -f1)" = "$(sha256sum out/$BIN | cut -d' ' -f1)" ] || { echo "programul nu a ajuns întreg pe panou"; exit 1; }
adb -s $S shell 'dmesg -w' </dev/null >"$D/kernel.txt" 2>&1 &
K=$!
adb -s $S shell "$CMD; echo GATA=\$?" </dev/null >"$D/stres.txt" 2>&1 &
A=$!
stop_() { sh_ "pkill $BIN" >/dev/null; kill $K $A 2>/dev/null; }

echo "Android $VER, DDR $(sh_ "$DDR"), vdd_log $(sh_ "$VDD") µV; $MB din $AVAIL MB, $MIN minute, în $D" | tee "$D/rezumat.txt"
echo "repaus la început: $(sh_ "$IDLE" | tr '\n' ' ')" | tee -a "$D/rezumat.txt"
echo "ora,pornit_s,temp_mC,frecventa_kHz,ddr" >"$D/masuratori.csv"
cod=; miss=0; n=0
while [ -z "$cod" ]; do
	r=$(sh_ "cat /proc/sys/kernel/random/boot_id; cut -d. -f1 /proc/uptime; cat /sys/class/thermal/thermal_zone0/temp; cat /sys/devices/system/cpu/cpu0/cpufreq/scaling_cur_freq; $DDR")
	if [ -z "$r" ]; then
		miss=$((miss + 1))
		[ $miss -ge 10 ] && { cod=4; m="NU MAI RĂSPUNDE"; break; }
		sleep 5; continue
	fi
	miss=0
	mapfile -t a <<<"$r"
	[ "${a[0]}" = "$BOOT" ] || { cod=3; m="A REPORNIT în timpul probei: Android $(sh_ getprop ro.build.version.release)"; break; }
	line="$(date +%H:%M:%S),${a[1]},${a[2]},${a[3]},${a[4]:-}"
	echo "$line" >>"$D/masuratori.csv"
	[ $((n % 6)) = 0 ] && echo "$line"
	n=$((n + 1))
	if [ "${a[2]}" -ge $((TMAX * 1000)) ]; then cod=5; m="OPRIT: ${a[2]} m°C, peste $TMAX °C"; break; fi
	if ! kill -0 $A 2>/dev/null; then
		if grep -aqE 'Hardware Error|Status: FAIL|erori [1-9]' "$D/stres.txt"; then
			cod=2; m="DATE STRICATE: $(grep -acE 'Hardware Error|erori [1-9]' "$D/stres.txt") rânduri de eroare"
		elif grep -aqE 'Status: PASS|erori 0' "$D/stres.txt" && grep -aq '^GATA=0' "$D/stres.txt"; then
			cod=0; m="FĂRĂ ERORI în $MIN minute"
		else
			cod=1; m="programul s-a oprit fără rezultat; vezi $D/stres.txt"
		fi
		break
	fi
	sleep "$PAS"
done
# La înghețare sau repornire, erorile de dinainte contează și ele.
[ $cod -ge 3 ] && m="$m; rânduri de eroare înainte: $(grep -acE 'Hardware Error' "$D/stres.txt")"
[ $cod = 3 ] || echo "repaus la final: $(sh_ "$IDLE" | tr '\n' ' ')" | tee -a "$D/rezumat.txt"
stop_
echo "$m" | tee -a "$D/rezumat.txt"
exit $cod
