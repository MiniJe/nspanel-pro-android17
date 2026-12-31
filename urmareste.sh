#!/usr/bin/env bash
# Urmărește Android 17 pornit pe panou; fără FARA_CLUSTER doar citește.
#
#   urmareste.sh [minute]     implicit 180
#
# Scrie în out/urmarire-<ora>/: masuratori.csv (la 30 s), kernel.txt și
# logcat.txt, transmise continuu, ca ultimele rânduri să fie deja pe PC dacă
# panoul repornește. Cu FARA_CLUSTER=da oprește întâi repausul comun al nucleelor
# (cluster-sleep, prin sysfs, doar până la repornire; cere `adb root`). Ieșire: 0 = a rezistat, 3 = a repornit, 4 = nu mai răspunde.
set -uo pipefail
export MSYS_NO_PATHCONV=1
cd "$(dirname "${BASH_SOURCE[0]}")"
. ./config.sh   # valorile tale: vezi config.example.env
S=$NSPANEL_SERIAL
MIN=${1:-180}
D=out/urmarire-$(date +%Y%m%d-%H%M%S)
mkdir -p "$D"
sh_() { timeout 15 adb -s $S shell "$@" </dev/null 2>/dev/null | tr -d '\r'; }

BOOT=$(sh_ cat /proc/sys/kernel/random/boot_id)
[ -n "$BOOT" ] || { echo "panoul nu răspunde"; exit 4; }
[ "$(sh_ getprop ro.build.version.release)" = 17 ] || { echo "panoul nu rulează Android 17"; exit 1; }

if [ "${FARA_CLUSTER:-}" = da ]; then
	sh_ 'for s in /sys/devices/system/cpu/cpu[0-3]/cpuidle/state2; do [ "$(cat $s/name)" = cluster-sleep ] && echo 1 >$s/disable; done'
	[ "$(sh_ 'cat /sys/devices/system/cpu/cpu[0-3]/cpuidle/state2/disable' | tr -d '\n')" = 1111 ] || { echo "cluster-sleep nu s-a oprit; nu urmăresc"; exit 1; }
	echo "cluster-sleep: oprit pe toate nucleele"
fi

# GPU_MHZ=200 limitează întâi placa video (din mers, doar până la repornire).
G=/sys/class/devfreq/ff400000.gpu
if [ -n "${GPU_MHZ:-}" ]; then
	sh_ "echo ${GPU_MHZ}000000 >$G/max_freq"
	[ "$(sh_ cat $G/max_freq)" = "${GPU_MHZ}000000" ] || { echo "limita plăcii video nu s-a pus; nu urmăresc"; exit 1; }
	echo "placa video: cel mult $GPU_MHZ MHz"
fi

adb -s $S shell 'dmesg -w' </dev/null >"$D/kernel.txt" 2>&1 &
K=$!
adb -s $S logcat -b main,system,crash -v threadtime </dev/null >"$D/logcat.txt" 2>&1 &
L=$!
trap 'kill $K $L 2>/dev/null' EXIT

echo "ora,pornit_s,temp_mC,cpu_pct,frecventa_kHz,mem_libera_kB,wifi,gpu_Hz,gpu_max_Hz" >"$D/masuratori.csv"
echo "$(date +%H:%M:%S) urmăresc $MIN minute, în $D"
end=$(($(date +%s) + MIN * 60)); pb=0; pt=0; miss=0; n=0
while [ "$(date +%s)" -lt $end ]; do
	r=$(sh_ 'cat /proc/sys/kernel/random/boot_id; cut -d. -f1 /proc/uptime; cat /sys/class/thermal/thermal_zone0/temp; head -1 /proc/stat; cat /sys/devices/system/cpu/cpu0/cpufreq/scaling_cur_freq; grep MemAvailable /proc/meminfo; cat /sys/class/net/wlan0/operstate; cat /sys/class/devfreq/ff400000.gpu/cur_freq /sys/class/devfreq/ff400000.gpu/max_freq')
	if [ -z "$r" ]; then
		miss=$((miss + 1))
		echo "$(date +%H:%M:%S) fără răspuns ($miss)"
		[ $miss -ge 10 ] && { echo "NU MAI RĂSPUNDE; ultimele rânduri în $D"; exit 4; }
		sleep 10; continue
	fi
	miss=0
	mapfile -t a <<<"$r"
	[ "${a[0]}" = "$BOOT" ] || { echo "$(date +%H:%M:%S) A REPORNIT: $(sh_ getprop ro.build.version.release); jurnale în $D"; exit 3; }
	read -r _ u ni s id io ir so st _ <<<"${a[3]}"
	t=$((u + ni + s + id + io + ir + so + st)); b=$((t - id - io))
	cpu=; [ $pt -gt 0 ] && [ $t -gt $pt ] && cpu=$(((b - pb) * 100 / (t - pt)))
	pt=$t; pb=$b
	line="$(date +%H:%M:%S),${a[1]},${a[2]},$cpu,${a[4]},$(tr -dc 0-9 <<<"${a[5]}"),${a[6]:-},${a[7]:-},${a[8]:-}"
	echo "$line" >>"$D/masuratori.csv"
	[ $((n % 20)) = 0 ] && echo "$line"
	n=$((n + 1))
	sleep 30
done
echo "A REZISTAT $MIN minute, fără repornire"
