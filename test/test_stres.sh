#!/usr/bin/env bash
# Probează deciziile din stres.sh cu un panou simulat, în șase scenarii.
# Rulează numai în containerul nspanel-test, unde nu există adb și nici panou:
#   docker run --rm --network none -v <proiect>:/p:ro nspanel-test bash /p/test/test_stres.sh
set -uo pipefail
[ -f /.dockerenv ] && ! command -v adb >/dev/null || { echo "doar în container, fără adb"; exit 1; }
cat >/usr/local/bin/adb <<'E'
#!/usr/bin/env bash
[ "$1" = -s ] && shift 2
[ "$1" = push ] && exit 0
shift; c="$*"
case "$c" in
*"boot_id; cut"*)
	k=$(($(cat n 2>/dev/null || echo 0) + 1)); echo $k >n
	id=aaa; t=65000
	[ "$CAZ" = repornit ] && [ $k -gt 2 ] && id=bbb
	[ "$CAZ" = cald ] && [ $k -gt 2 ] && t=90000
	[ "$CAZ" = mut ] && [ $k -gt 1 ] && exit 0
	printf '%s\r\n' $id 100 $t 1512000 450 ;;
*boot_id*) echo aaa ;;
"id -u") echo 0 ;;
*build.version*) echo 17 ;;
*MemAvailable*) echo "MemAvailable:     921600 kB" ;;
*sha256sum*) sha256sum out/stressapptest ;;
"dmesg -w") exec sleep 60 ;;
*pkill* | chmod*) ;;
*regulator*) echo 1100000 ;;
*"-W --printsec"*)
	case "$CAZ" in
	curat) sleep 3; echo "Status: PASS - please verify no corrected errors"; echo "GATA=0" ;;
	stricat) sleep 3; echo "Hardware Error: miscompare on CPU 2(0x4) at 0x7f"; echo "Status: FAIL - test discovered HW problems"; echo "GATA=1" ;;
	oprit) sleep 2; echo Killed; echo "GATA=137" ;;
	*) exec sleep 60 ;;
	esac ;;
*rate_mhz*) echo 450 ;;
esac
E
chmod +x /usr/local/bin/adb

caz() {
	mkdir -p "/tmp/$1/out"
	cp /p/stres.sh "/tmp/$1/"
	cp /p/out/stressapptest "/tmp/$1/out/"
	cd "/tmp/$1" || exit 1
	CAZ=$1 PAS=1 timeout 90 bash "/tmp/$1/stres.sh" 1 >iesire 2>&1
	local cod=$?
	[ $cod = "$2" ] && echo -n "OK   " || { echo -n "ESEC "; touch /tmp/esec; }
	echo "$1: cod $cod, așteptat $2 | $(tail -n 1 iesire)"
}
for c in "curat 0" "stricat 2" "oprit 1" "repornit 3" "cald 5" "mut 4"; do
	# shellcheck disable=SC2086
	caz $c &
done
wait
[ ! -e /tmp/esec ]
