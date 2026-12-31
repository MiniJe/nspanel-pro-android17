#!/usr/bin/env bash
# Pornirea automată în Android 17 (etapa 1 a instalării permanente, 2026-12-29).
#
#   pornire-automata.sh stare   ce e în misc și în zonele de pornire; nu scrie nimic
#   pornire-automata.sh da      scrie comanda `boot-recovery` în misc (la 16 KiB)
#   pornire-automata.sh nu      șterge comanda (primii 32 KiB din misc)
#
# Cu comanda scrisă, U-Boot alege `recovery` la fiecare alimentare, iar acolo stă
# încărcătorul nostru, care pornește Android 17 din `backup`. Fără ea pornește
# Android 8.1 din `boot`. U-Boot nu șterge niciodată comanda; o șterge doar
# încărcătorul, după trei porniri neconfirmate (loader/init), sau `nu` de aici.
#
# Regula de siguranță (WallView, incidentul din 2026-11-11): cât timp comanda e
# scrisă, U-Boot își ia arborele de dispozitive din `recovery`. Un `recovery`
# stricat ar lăsa atunci panoul fără modul Loader. De aceea:
#   - `da` scrie numai dacă `recovery` e exact încărcătorul verificat, cu DTB-ul
#     original, iar `backup` e o imagine verificată, pornită și confirmată;
#   - `recovery` nu se scrie niciodată cât timp comanda e în misc: întâi `nu`.
# Scrie numai în `misc`.
set -euo pipefail
export MSYS_NO_PATHCONV=1

. "$(dirname "${BASH_SOURCE[0]}")/config.sh"   # valorile tale: vezi config.example.env
SERIAL=$NSPANEL_SERIAL
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && (pwd -W 2>/dev/null || pwd))
OUT=$HERE/out
LOADER=$OUT/${RECOVERY:-recovery-v3.img}
MISC=/dev/block/by-name/misc
COMANDA=boot-recovery
# U-Boot citește comanda de la 16 KiB: blocul 8 de câte 2048 de octeți.
BLOC=8

die() { echo "OPRIT: $*" >&2; exit 1; }
sh_() { adb -s "$SERIAL" shell "$@" </dev/null | tr -d '\r'; }
sum() { sha256sum "$1" | cut -d' ' -f1; }
device_sum() { sh_ "sha256sum /dev/block/by-name/$1" | cut -d' ' -f1; }

panou() {
	[ "$(adb -s "$SERIAL" get-state 2>/dev/null | tr -d '\r')" = device ] || die "panoul nu răspunde prin adb"
	if [ "$(sh_ id -u)" != 0 ]; then
		adb -s "$SERIAL" root >/dev/null
		sleep 2
		timeout 30 adb -s "$SERIAL" wait-for-device
		[ "$(sh_ id -u)" = 0 ] || die "adb nu a primit drepturi de root"
	fi
	[ "$(sh_ "[ -b $MISC ] && echo da")" = da ] || die "nu găsesc partiția misc"
}

comanda() { sh_ "dd if=$MISC bs=2048 skip=$BLOC count=1 2>/dev/null" | tr -d '\0'; }
contor() { sh_ "dd if=$MISC bs=512 skip=2046 count=1 2>/dev/null" | tr -d '\0'; }
# Suma primilor 32 KiB din misc, cum sunt pe panou.
zona() { sh_ "dd if=$MISC bs=512 count=64 2>/dev/null | sha256sum" | cut -d' ' -f1; }

# Ce trebuie să fie în primii 32 KiB: $1 = cu sau fără comandă.
asteptat() {
	local c=
	[ "$1" = cu ] && c=$COMANDA
	{
		head -c $((BLOC * 2048)) /dev/zero
		printf '%s' "$c"
		head -c $((32768 - BLOC * 2048 - ${#c})) /dev/zero
	} | sha256sum | cut -d' ' -f1
}

# Imaginea din out/ care e acum în `backup`, sau nimic.
imagine_backup() {
	local have=$1 f
	for f in "$OUT"/backup-*.img; do
		[ "$(sum "$f")" = "$have" ] && { echo "$f"; return; }
	done
}

stare() {
	local c z
	c=$(comanda)
	z=$(zona)
	echo "sistem pornit:   Android $(sh_ getprop ro.build.version.release), de $(sh_ "cut -d. -f1 /proc/uptime") s"
	if [ "$z" = "$(asteptat cu)" ]; then
		echo "comanda:         $COMANDA (pornire automată în Android 17)"
	elif [ "$z" = "$(asteptat fara)" ]; then
		echo "comanda:         lipsește (la alimentare pornește Android 8.1)"
	else
		echo "comanda:         conținut neașteptat în primii 32 KiB: '$c'"
	fi
	echo "contor:          $(contor)"
	[ "$(device_sum recovery)" = "$(sum "$LOADER")" ] &&
		echo "recovery:        încărcătorul ($(basename "$LOADER"))" ||
		echo "recovery:        ALTCEVA decât $(basename "$LOADER")"
	local b
	b=$(imagine_backup "$(device_sum backup)")
	[ -n "$b" ] && echo "backup:          $(basename "$b")" || echo "backup:          nicio imagine cunoscută"
}

case "${1:-}" in
stare)
	panou
	stare
	;;
da)
	[ "${MYLAN_ACORD:-}" = da ] || die "scrie în misc și schimbă ce pornește la alimentare: cere acordul, apoi MYLAN_ACORD=da"
	panou
	[ "$(sh_ getprop ro.build.version.release)" = 17 ] || die "se armează numai din Android 17 pornit"
	[ "$(sh_ getprop sys.boot_completed)" = 1 ] || die "Android 17 încă pornește"
	[ "$(contor)" = "MYLAN-TRIES=0" ] || die "pornirea nu e confirmată: $(contor)"
	[ "$(device_sum recovery)" = "$(sum "$LOADER")" ] || die "recovery nu e $(basename "$LOADER"); nu scriu comanda"
	py -I "$HERE/pack.py" check loader "$LOADER" --stock-dtb "$OUT/stock.dtb"
	b=$(imagine_backup "$(device_sum backup)")
	[ -n "$b" ] || die "backup nu conține o imagine din out/; nu scriu comanda"
	py -I "$HERE/pack.py" check slot "$b"
	z=$(zona)
	if [ "$z" = "$(asteptat cu)" ]; then
		echo "comanda e deja scrisă"
	else
		[ "$z" = "$(asteptat fara)" ] || die "primii 32 KiB din misc au conținut neașteptat; nu scriu peste el"
		sh_ "printf '%s' $COMANDA | dd of=$MISC bs=2048 seek=$BLOC count=1 conv=sync,fsync,notrunc 2>/dev/null; sync; blockdev --flushbufs $MISC"
		[ "$(zona)" = "$(asteptat cu)" ] || die "comanda recitită diferit; rulează: pornire-automata.sh nu"
		echo "comanda scrisă și recitită"
	fi
	stare
	;;
nu)
	[ "${MYLAN_ACORD:-}" = da ] || die "scrie în misc și schimbă ce pornește la alimentare: cere acordul, apoi MYLAN_ACORD=da"
	panou
	sh_ "dd if=/dev/zero of=$MISC bs=512 count=64 conv=fsync,notrunc 2>/dev/null; sync; blockdev --flushbufs $MISC"
	[ "$(zona)" = "$(asteptat fara)" ] || die "primii 32 KiB din misc nu sunt zerouri după ștergere"
	echo "comanda ștearsă și recitită; următoarea pornire e Android 8.1"
	stare
	;;
*)
	sed -n '2,20p' "${BASH_SOURCE[0]}"
	exit 2
	;;
esac
