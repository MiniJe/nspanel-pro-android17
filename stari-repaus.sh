#!/usr/bin/env bash
# Alege ce stări de repaus pot folosi nucleele, doar până la repornire.
#
#   stari-repaus.sh toate|usor|nucleu|comun      apoi arată de câte ori pe secundă
#     toate   ca din fabrică          usor    doar WFI
#     nucleu  doar cpu-sleep          comun   doar cluster-sleep
#   stari-repaus.sh masoara
#
# Cere `adb root`. Cu o singură stare lăsată, fiecare pauză trece prin ea: așa se
# provoacă repede ce în mod normal apare rar.
set -uo pipefail
export MSYS_NO_PATHCONV=1
. "$(dirname "${BASH_SOURCE[0]}")/config.sh"   # valorile tale: vezi config.example.env
S=$NSPANEL_SERIAL
case "${1:-}" in
toate) o="0 0 0" ;;
usor) o="0 1 1" ;;
nucleu) o="1 0 1" ;;
comun) o="1 1 0" ;;
masoara) o= ;;
*) sed -n '2,11p' "$0"; exit 2 ;;
esac
if [ -n "$o" ]; then
	read -r a b c <<<"$o"
	timeout 15 adb -s $S shell "for d in /sys/devices/system/cpu/cpu[0-3]/cpuidle; do echo $a >\$d/state0/disable; echo $b >\$d/state1/disable; echo $c >\$d/state2/disable; done" </dev/null
	have=$(timeout 15 adb -s $S shell 'cat /sys/devices/system/cpu/cpu[0-3]/cpuidle/state[0-2]/disable' </dev/null | tr -d '\r\n')
	[ "$have" = "$a$b$c$a$b$c$a$b$c$a$b$c" ] || { echo "stările nu s-au schimbat: $have"; exit 1; }
fi
timeout 30 adb -s $S shell 'adun() { for i in 0 1 2; do s=0; for c in /sys/devices/system/cpu/cpu[0-3]/cpuidle/state$i; do s=$((s + $(cat $c/usage))); done; echo $s; done; }
x=$(adun); sleep 8; y=$(adun); set -- $x $y
echo "pe secundă: WFI $((($4 - $1) / 8)), cpu-sleep $((($5 - $2) / 8)), cluster-sleep $((($6 - $3) / 8)); $(cat /sys/class/thermal/thermal_zone0/temp) m°C"' </dev/null | tr -d '\r' | sed "s/^/${1}: /"
