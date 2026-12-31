#!/usr/bin/env bash
# Proba Android 17 pe NSPanel Pro, din Android 8.1 pornit și conectat prin USB.
#
# DIN 2026-12-29 NU SE MAI FOLOSEȘTE pe panoul autorului: după etapa 2 Android 8.1 nu mai
# pornește (README, „Instalarea permanentă, etapa 2”). Vezi actualizeaza.sh.
#
#   proba.sh verifica    imaginile, copia și panoul; nu scrie nimic
#   proba.sh scrie       stback, cache, backup, apoi recovery, fiecare recitită
#   proba.sh reia        pornește din nou Android 17, cu datele lui păstrate
#   proba.sh schimba     scrie backup, recovery și misc, apoi pornește Android 17 cu
#                        datele lui păstrate (pentru imaginile cu altă viteză a memoriei)
#   proba.sh porneste    adb reboot recovery (o singură pornire în Android 17)
#   proba.sh jurnal      jurnalul încărcătorului din misc, în out/jurnal-*.txt
#   proba.sh revino      pune la loc zonele de probă din copie
#
# MHZ=450 înainte de comandă alege imaginile făcute de viteza-memorie.py 450.
# VARIANTA=gpu200 alege imaginea făcută de limita-gpu.sh (placa video la 200 MHz).
#
# Scrie numai în zonele din SCRIE. Imaginile merg direct în partiție, prin
# adb_stream.py, nu prin /data și nu prin clientul adb (pe Windows trunchiază). Android 17, odată pornit, scrie
# singur și în metadata și misc.
#
# `scrie` și `porneste` se fac în aceeași sesiune Android 8.1: la fiecare pornire,
# install-recovery.sh din fabrică pune la loc recovery-ul original.
set -euo pipefail
export MSYS_NO_PATHCONV=1

. "$(dirname "${BASH_SOURCE[0]}")/config.sh"   # valorile tale: vezi config.example.env
SERIAL=$NSPANEL_SERIAL
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && (pwd -W 2>/dev/null || pwd))
OUT=$HERE/out
COPY=${NSPANEL_BACKUP:?pune NSPANEL_BACKUP în config.env}
# recovery la sfârșit: până atunci, repornirea în recovery dă tot sistemul din fabrică
SCRIE=(stback cache backup recovery)
declare -A IMG=([stback]=super-mylan.img [cache]=cache-proba.img [backup]=backup-mylan.img [recovery]=recovery-mylan.img)
SUMS=PROBA-SHA256SUMS
V=${VARIANTA:-${MHZ:-}}
if [ -n "$V" ]; then
	IMG[backup]=backup-$V.img
	[ ! -f "$OUT/recovery-$V.img" ] || IMG[recovery]=recovery-$V.img
	SUMS=PROBA-$V-SHA256SUMS
fi
# Fișierul de sume spune din ce imagini e făcută varianta (de pildă încărcătorul v2).
if [ -f "$OUT/$SUMS" ]; then
	for p in backup recovery; do
		n=$(sed -n "s/^[0-9a-f]* \*\?\($p-[A-Za-z0-9]*\.img\)\$/\1/p" "$OUT/$SUMS")
		[ -z "$n" ] || IMG[$p]=$n
	done
fi
declare -A NODE=([misc]=mmcblk1p3 [recovery]=mmcblk1p7 [backup]=mmcblk1p8 [cache]=mmcblk1p10 [metadata]=mmcblk1p12 [stback]=mmcblk1p19)

die() { echo "OPRIT: $*" >&2; exit 1; }
sh_() { adb -s "$SERIAL" shell "$@" </dev/null | tr -d '\r'; }
sum() { sha256sum "$1" | cut -d' ' -f1; }
device_sum() { sh_ "sha256sum /dev/block/${NODE[$1]}" | cut -d' ' -f1; }

panel() {
	[ "$(adb -s "$SERIAL" get-state 2>/dev/null | tr -d '\r')" = device ] || die "panoul nu răspunde prin adb"
	[ "$(sh_ getprop ro.build.version.release)" = 8.1.0 ] || die "panoul nu rulează Android 8.1"
	[ "$(sh_ getprop sys.boot_completed)" = 1 ] || die "Android 8.1 încă pornește"
	[ "$(sh_ getprop init.svc.flash_recovery)" = stopped ] || die "flash_recovery nu s-a încheiat"
	if [ "$(sh_ id -u)" != 0 ]; then
		adb -s "$SERIAL" root >/dev/null
		sleep 2
		timeout 30 adb -s "$SERIAL" wait-for-device
		[ "$(sh_ id -u)" = 0 ] || die "adb nu a primit drepturi de root"
	fi
	local p size
	for p in "${!NODE[@]}"; do
		[ "$(sh_ readlink "/dev/block/by-name/$p")" = "/dev/block/${NODE[$p]}" ] || die "$p nu e ${NODE[$p]}"
		size=$(sh_ "blockdev --getsize64 /dev/block/${NODE[$p]}")
		[ "$size" = "$(stat -c %s "$COPY/partitions/$p.img")" ] || die "$p are $size octeți, altfel decât în copie"
	done
	echo "panou: Android 8.1, partițiile sunt cele din copie"
}

copy_ok() {
	(cd "$COPY" && grep -E "partitions/($(IFS='|'; echo "${!NODE[*]}" | tr ' ' '|'))\.img" SHA256SUMS | sha256sum -c --quiet -) ||
		die "copia nu se potrivește cu SHA256SUMS"
	echo "copie: zonele de probă corecte"
}

# Imaginile completate cu zerouri până la mărimea partiției, ca suma recitită
# să acopere toată zona.
images() {
	[ -f "$OUT/$SUMS" ] || die "lipsește $SUMS; imaginile nu au fost încă verificate"
	(cd "$OUT" && sha256sum -c --quiet "$SUMS") || die "o imagine s-a schimbat după verificare"
	local p size
	for p in "${SCRIE[@]}"; do
		grep -q " \*\?${IMG[$p]}\$" "$OUT/$SUMS" || die "${IMG[$p]} nu e în $SUMS"
		size=$(stat -c %s "$OUT/${IMG[$p]}")
		[ "$size" = "$(stat -c %s "$COPY/partitions/$p.img")" ] || die "${IMG[$p]} nu are mărimea partiției $p"
	done
	py -I "$HERE/pack.py" check loader "$OUT/${IMG[recovery]}" --stock-dtb "$OUT/stock.dtb"
	py -I "$HERE/pack.py" check slot "$OUT/${IMG[backup]}"
}

unmounted() { ! sh_ cat /proc/mounts | grep -qE "^/dev/block/(by-name/$1|${NODE[$1]}) "; }

# put <partiție> <fișier>
put() {
	local want have
	want=$(sum "$2")
	[ "$(device_sum "$1")" != "$want" ] || { echo "  $1: deja identică, nu o mai scriu"; return; }
	# Cu comanda de pornire în misc, U-Boot își ia arborele de dispozitive din
	# recovery: un recovery scris pe jumătate ar lăsa panoul fără modul Loader.
	if [ "$1" = recovery ]; then
		[ -z "$(sh_ "dd if=/dev/block/${NODE[misc]} bs=2048 skip=8 count=1 2>/dev/null" | tr -d '\0')" ] ||
			die "comanda de pornire e în misc; întâi pornire-automata.sh nu, apoi scriu recovery"
	fi
	unmounted "$1" || sh_ "umount /$1" || true
	unmounted "$1" || die "$1 e montată și nu se poate demonta; nu am scris în ea"
	echo "scriu $1 ..."
	py -I "$HERE/adb_stream.py" "$SERIAL" "$2" "dd of=/dev/block/${NODE[$1]} bs=1048576 2>&1"
	sh_ sync
	sh_ "blockdev --flushbufs /dev/block/${NODE[$1]}"
	have=$(device_sum "$1")
	[ "$want" = "$have" ] || die "$1 recitită diferit: $have în loc de $want. Nu reporni în recovery; rulează revino."
	echo "  $1: recitită, identică"
}

case "${1:-}" in
verifica)
	panel
	copy_ok
	for p in recovery backup stback misc; do
		[ "$(device_sum $p)" = "$(sum "$COPY/partitions/$p.img")" ] && echo "  $p: ca în copie" || echo "  $p: diferă de copie"
	done
	images
	;;
scrie)
	panel
	copy_ok
	images
	for p in "${SCRIE[@]}"; do put "$p" "$OUT/${IMG[$p]}"; done
	put misc "$COPY/partitions/misc.img"    # contorul de încercări, de la zero
	echo "scris; urmează: proba.sh porneste, fără altă repornire între timp"
	;;
reia)
	# Android 17 pornit din nou cu datele lui: 8.1 rescrie la pornire doar recovery.
	panel
	images
	for p in stback backup; do
		[ "$(device_sum "$p")" = "$(sum "$OUT/${IMG[$p]}")" ] || die "$p nu conține imaginea de probă; rulează scrie"
	done
	put recovery "$OUT/${IMG[recovery]}"
	put misc "$COPY/partitions/misc.img"
	[ "${MYLAN_ACORD:-}" = da ] || die "recovery e scris; pornirea cere acordul utilizatorului, apoi MYLAN_ACORD=da"
	adb -s "$SERIAL" reboot recovery
	echo "pornit spre Android 17, cu datele păstrate"
	;;
schimba)
	[ "${MYLAN_ACORD:-}" = da ] || die "scrie în backup, recovery și misc: cere întâi acordul utilizatorului, apoi MYLAN_ACORD=da"
	panel
	copy_ok
	images
	[ "$(device_sum stback)" = "$(sum "$OUT/${IMG[stback]}")" ] || die "stback nu conține imaginea de probă; rulează scrie"
	put backup "$OUT/${IMG[backup]}"
	put recovery "$OUT/${IMG[recovery]}"
	put misc "$COPY/partitions/misc.img"
	adb -s "$SERIAL" reboot recovery
	echo "pornit spre Android 17 (${IMG[backup]}), cu datele păstrate"
	;;
porneste)
	[ "${MYLAN_ACORD:-}" = da ] || die "cere întâi acordul utilizatorului, apoi MYLAN_ACORD=da (README.md, Incidentul)"
	panel
	for p in "${SCRIE[@]}"; do
		[ "$(device_sum "$p")" = "$(sum "$OUT/${IMG[$p]}")" ] || die "$p nu mai conține imaginea de probă; rulează din nou scrie"
	done
	adb -s "$SERIAL" reboot recovery
	echo "pornit spre Android 17"
	;;
jurnal)
	panel
	f=$OUT/jurnal-$(date +%Y%m%d-%H%M%S)
	adb -s "$SERIAL" pull "/dev/block/${NODE[misc]}" "$f.img" >/dev/null
	echo "contor: $(dd if="$f.img" bs=512 skip=2046 count=1 2>/dev/null | tr -d '\0')"
	dd if="$f.img" bs=512 skip=4096 count=2048 2>/dev/null | tr -d '\0' >"$f.txt"
	rm "$f.img"
	grep -a '^mylan-loader' "$f.txt"
	;;
revino)
	panel
	copy_ok
	for p in recovery backup cache stback misc; do
		if [ "$(device_sum $p)" = "$(sum "$COPY/partitions/$p.img")" ]; then
			echo "  $p: deja ca în copie"
		else
			put "$p" "$COPY/partitions/$p.img"
		fi
	done
	echo "metadata e montată de Android 8.1 și rămâne cum e; copia ei: partitions/metadata.img"
	;;
*)
	sed -n '2,21p' "${BASH_SOURCE[0]}"
	exit 2
	;;
esac
