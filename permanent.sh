#!/usr/bin/env bash
# FOLOSIT O SINGURĂ DATĂ, pe 2026-12-29: panoul e deja mutat. Păstrat ca evidență.
#
# Etapa 2 a instalării permanente (2026-12-29): /data al Android 17 trece din zona
# de probă (352 MB în `cache`) în partiția `userdata` (3,7 GB). Datele Android 8.1
# din `userdata` se șterg definitiv; de aici Android 8.1 nu mai poate porni.
#
#   permanent.sh verifica    condițiile de plecare; nu scrie nimic
#   permanent.sh repetitie   probează trecerea lui /data în „doar citire” și
#                            verificarea lui, apoi repornește; nu scrie în userdata
#   permanent.sh muta        șterge userdata, scrie imaginea permanentă în `backup`,
#                            copiază /data în userdata, îl mărește și repornește
#
# `muta` cere MYLAN_STERGE_USERDATA=da, adică acordul utilizatorului dat în chat
# pentru ștergerea definitivă. Se rulează din Android 17 pornit din imaginea
# stabilă, cu încărcătorul v2 și comanda de pornire scrise (pornire-automata.sh).
#
# Ordinea pașilor e aleasă ca o întrerupere să lase mereu ceva care pornește:
#   1. userdata golită       imaginea veche pornește în continuare din zona de probă
#   2. imaginea permanentă   dacă panoul repornește acum, Android 17 formatează singur
#      scrisă în `backup`    userdata goală (fstab: formattable) și pornește fără date
#   3. /data copiat          până la capăt, sursa din `cache` rămâne neatinsă
# Scrie în: userdata, backup. Zona de probă din `cache` rămâne cum era.
set -euo pipefail
export MSYS_NO_PATHCONV=1

. "$(dirname "${BASH_SOURCE[0]}")/config.sh"   # valorile tale: vezi config.example.env
SERIAL=$NSPANEL_SERIAL
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && (pwd -W 2>/dev/null || pwd))
OUT=$HERE/out
# Copia panoului din fabrică, în două locuri (config.env); scriptul le cere pe amândouă.
COPII=("${NSPANEL_BACKUP:?pune NSPANEL_BACKUP în config.env}" "${NSPANEL_BACKUP2:?pune NSPANEL_BACKUP2 în config.env}")
U=/dev/block/by-name/userdata
D=/dev/block/mapper/data_proba
B=/dev/block/by-name/backup
VECHE=backup-stabil.img
NOUA=backup-permanent.img
INCARCATOR=recovery-v2.img

die() { echo "OPRIT: $*" >&2; exit 1; }
pas() { echo; echo "== $(date +%T) $*"; }
sh_() { adb -s "$SERIAL" shell "$@" </dev/null | tr -d '\r'; }
sum() { sha256sum "$1" | cut -d' ' -f1; }
device_sum() { sh_ "sha256sum $1" | cut -d' ' -f1; }
marime() { sh_ "blockdev --getsize64 $1"; }

conditii() {
	[ "$(adb -s "$SERIAL" get-state 2>/dev/null | tr -d '\r')" = device ] || die "panoul nu răspunde prin adb"
	if [ "$(sh_ id -u)" != 0 ]; then
		adb -s "$SERIAL" root >/dev/null
		sleep 2
		timeout 30 adb -s "$SERIAL" wait-for-device
		[ "$(sh_ id -u)" = 0 ] || die "adb nu a primit drepturi de root"
	fi
	[ "$(sh_ getprop ro.build.version.release)" = 17 ] || die "panoul nu rulează Android 17"
	[ "$(sh_ getprop sys.boot_completed)" = 1 ] || die "Android 17 încă pornește"
	[ "$(sh_ getprop ro.boot.fstab_suffix)" = nspanel_proba ] || die "Android 17 nu e pornit din imaginea de probă"
	[ "$(sh_ "readlink -f $D")" = "$(sh_ "grep ' /data ' /proc/mounts | cut -d' ' -f1")" ] || die "/data nu e zona de probă"
	! sh_ cat /proc/mounts | grep -qE "by-name/userdata|$(sh_ "readlink -f $U") " || die "userdata e montată"
	[ "$(sh_ "dd if=/dev/block/by-name/misc bs=2048 skip=8 count=1 2>/dev/null" | tr -d '\0')" = boot-recovery ] ||
		die "comanda de pornire automată nu e scrisă (pornire-automata.sh da)"
	[ "$(sh_ "dd if=/dev/block/by-name/misc bs=512 skip=2046 count=1 2>/dev/null" | tr -d '\0')" = "MYLAN-TRIES=0" ] ||
		die "pornirea nu e confirmată"
	(cd "$OUT" && sha256sum -c --quiet PROBA-permanent-SHA256SUMS && sha256sum -c --quiet PROBA-stabil-SHA256SUMS) ||
		die "o imagine s-a schimbat după verificare"
	[ "$(device_sum /dev/block/by-name/recovery)" = "$(sum "$OUT/$INCARCATOR")" ] || die "recovery nu e $INCARCATOR"
	[ "$(device_sum $B)" = "$(sum "$OUT/$VECHE")" ] || die "backup nu e $VECHE"
	py -I "$HERE/pack.py" check slot "$OUT/$NOUA" | tr -d '\r' >"$OUT/.permanent-check.txt"
	grep -q ' mylan.permanent=1$' "$OUT/.permanent-check.txt" || die "$NOUA nu are mylan.permanent=1"
	! grep -q 'fstab_suffix' "$OUT/.permanent-check.txt" || die "$NOUA folosește încă fstab-ul de probă"
	rm -f "$OUT/.permanent-check.txt"
	[ "$(stat -c %s "$OUT/$NOUA")" = "$(marime $B)" ] || die "$NOUA nu are mărimea partiției backup"
	local c
	for c in "${COPII[@]}"; do
		[ -s "$c/partitions/userdata.img" ] && [ -s "$c/SHA256SUMS" ] || die "lipsește copia panoului din $c"
	done
	md=$(marime $D); mu=$(marime $U)
	[ "$md" -gt 0 ] && [ "$md" -lt "$mu" ] || die "mărimi neașteptate: zona de probă $md, userdata $mu"
	for t in e2fsck resize2fs tune2fs blkdiscard; do
		[ -n "$(sh_ "which $t")" ] || die "Android 17 nu are $t"
	done
	echo "condiții îndeplinite: Android 17 de probă, încărcător v2, comandă scrisă, două copii ale panoului"
	echo "  zona de probă: $md octeți, din care folosiți $(sh_ "df -k /data | tail -1" | awk '{print $3}') KiB"
	echo "  userdata:      $mu octeți, semnătura ext4 la octetul 1080: $(sh_ "dd if=$U bs=1 skip=1080 count=2 2>/dev/null | od -A n -t x1" | tr -d ' ')"
}

# /data în „doar citire” pentru toată lumea: jurnalul e golit, deci zona de probă
# e un sistem de fișiere curat, care se poate copia bloc cu bloc.
ingheata() {
	sh_ "stop; sleep 3; sync; echo u > /proc/sysrq-trigger; sleep 3; sync"
	sh_ "grep ' /data ' /proc/mounts" | grep -q ' ro,' || die "/data nu a trecut în doar citire"
	echo "  /data e în doar citire"
}

case "${1:-}" in
verifica)
	conditii
	;;
repetitie)
	conditii
	pas "trec /data în doar citire"
	ingheata
	pas "verific zona de probă (e2fsck, fără scriere)"
	sh_ "e2fsck -fn $D 2>&1 | tail -4; echo ieșire e2fsck: \$?"
	pas "repornesc"
	adb -s "$SERIAL" reboot
	;;
muta)
	[ "${MYLAN_STERGE_USERDATA:-}" = da ] ||
		die "șterge definitiv datele Android 8.1: cere acordul utilizatorului, apoi MYLAN_STERGE_USERDATA=da"
	conditii
	md=$(marime $D); mu=$(marime $U)

	pas "1/6 golesc userdata (de aici nu mai există întoarcere la datele Android 8.1)"
	sh_ "blkdiscard $U 2>&1; echo ieșire blkdiscard: \$?"
	rest=$(sh_ "dd if=$U bs=1048576 2>/dev/null | tr -d '\\000' | wc -c")
	if [ "$rest" != 0 ]; then
		echo "  după golire au rămas $rest octeți nenuli; scriu zerouri peste toată partiția"
		sh_ "dd if=/dev/zero of=$U bs=1048576 conv=fsync 2>&1 | tail -1; sync"
		rest=$(sh_ "dd if=$U bs=1048576 2>/dev/null | tr -d '\\000' | wc -c")
	fi
	[ "$rest" = 0 ] || die "userdata nu e goală după ștergere ($rest octeți nenuli); imaginea veche pornește în continuare"
	echo "  userdata recitită în întregime: numai zerouri"

	pas "2/6 scriu imaginea permanentă în backup"
	py -I "$HERE/adb_stream.py" "$SERIAL" "$OUT/$NOUA" "dd of=$B bs=1048576 2>&1" | tail -1
	sh_ "sync; blockdev --flushbufs $B"
	[ "$(device_sum $B)" = "$(sum "$OUT/$NOUA")" ] ||
		die "backup recitită diferit. NU reporni: scrie din nou $NOUA sau $VECHE în backup"
	echo "  backup: recitită, identică cu $NOUA"

	pas "3/6 trec /data în doar citire"
	ingheata

	pas "4/6 copiez zona de probă în userdata"
	sh_ "dd if=$D of=$U bs=1048576 conv=fsync 2>&1 | tail -1; sync; blockdev --flushbufs $U"
	a=$(device_sum $D)
	b=$(sh_ "dd if=$U bs=1048576 count=$((md / 1048576)) 2>/dev/null | sha256sum" | cut -d' ' -f1)
	[ "$((md % 1048576))" = 0 ] && [ "$a" = "$b" ] || die "copia din userdata diferă de zona de probă; rulează din nou muta sau repornește (Android 17 formatează userdata)"
	echo "  copie identică cu zona de probă ($md octeți)"

	pas "5/6 verific și măresc sistemul de fișiere la toată partiția"
	sh_ "e2fsck -fy $U 2>&1 | tail -3; echo ieșire e2fsck: \$?" | tee "$OUT/.fsck1.txt"
	grep -qE '^ieșire e2fsck: [01]$' "$OUT/.fsck1.txt" || die "e2fsck a găsit erori grave în copie; zona de probă e neatinsă"
	sh_ "resize2fs $U 2>&1 | tail -3; echo ieșire resize2fs: \$?" | tee "$OUT/.resize.txt"
	grep -q '^ieșire resize2fs: 0$' "$OUT/.resize.txt" || die "resize2fs nu a reușit; zona de probă e neatinsă"
	sh_ "e2fsck -fn $U 2>&1 | tail -3; echo ieșire e2fsck: \$?" | tee "$OUT/.fsck2.txt"
	grep -q '^ieșire e2fsck: 0$' "$OUT/.fsck2.txt" || die "sistemul de fișiere mărit nu e curat; zona de probă e neatinsă"
	blocuri=$(sh_ "tune2fs -l $U" | sed -n 's/^Block count: *//p')
	[ "$blocuri" = "$((mu / 4096))" ] || die "sistemul de fișiere are $blocuri blocuri, nu $((mu / 4096))"
	echo "  sistem de fișiere curat, $blocuri blocuri de 4 KiB ($((mu / 1048576)) MiB)"
	rm -f "$OUT/.fsck1.txt" "$OUT/.fsck2.txt" "$OUT/.resize.txt"

	pas "6/6 repornesc în Android 17 cu /data în userdata"
	sh_ "sync"
	adb -s "$SERIAL" reboot || sh_ "echo b > /proc/sysrq-trigger" || true
	echo "gata; urmează asteapta-pornirea.sh și verificarea lui /data"
	;;
*)
	sed -n '2,23p' "${BASH_SOURCE[0]}"
	exit 2
	;;
esac
