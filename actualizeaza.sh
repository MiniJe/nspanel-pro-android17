#!/usr/bin/env bash
# Schimbă imaginea Android 17 pe panoul cu instalare permanentă (după etapa 2:
# /data în userdata, Android 8.1 nu mai poate porni). Se rulează din Android 17.
#
#   actualizeaza.sh stare          ce imagini sunt în `backup` și în rezerva din `cache`
#   actualizeaza.sh <varianta>     scrie out/backup-<varianta>.img în `backup` și repornește
#                                  (de pildă: actualizeaza.sh permanent200)
#   actualizeaza.sh rezerva        copiază în `cache` imaginea din `backup`, după ce
#                                  aceasta a pornit și a fost confirmată
#   actualizeaza.sh repara         pune în `backup` imaginea din rezervă, când `backup`
#                                  e stricată (panoul a pornit din rezervă)
#
# Scrierile cer MYLAN_ACORD=da.
#
# Panoul are două copii ale sistemului (încărcătorul v3, loader/init): `backup` și
# rezerva de la începutul lui `cache`. Încărcătorul pornește rezerva când `backup` nu
# trece verificarea sau după trei porniri neconfirmate. De aceea:
#   - o imagine nouă se scrie numai în `backup`; rezerva rămâne cea veche, bună;
#   - `rezerva` se rulează abia după ce imaginea nouă a pornit, a fost confirmată și
#     a mers o vreme; niciodată în aceeași pornire cu scrierea lui `backup`;
#   - nu se scriu amândouă fără o pornire confirmată între ele.
# Acceptă numai imagini cu mylan.permanent=1 și fără fstab-ul de probă.
set -euo pipefail
export MSYS_NO_PATHCONV=1

. "$(dirname "${BASH_SOURCE[0]}")/config.sh"   # valorile tale: vezi config.example.env
SERIAL=$NSPANEL_SERIAL
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && (pwd -W 2>/dev/null || pwd))
OUT=$HERE/out
B=/dev/block/by-name/backup
C=/dev/block/by-name/cache
MARIME=117440512

die() { echo "OPRIT: $*" >&2; exit 1; }
sh_() { adb -s "$SERIAL" shell "$@" </dev/null | tr -d '\r'; }
sum() { sha256sum "$1" | cut -d' ' -f1; }
suma_backup() { sh_ "sha256sum $B" | cut -d' ' -f1; }
suma_rezerva() { sh_ "dd if=$C bs=1048576 count=$((MARIME / 1048576)) 2>/dev/null | sha256sum" | cut -d' ' -f1; }
# imagine <sumă>: fișierul din out/ cu acea sumă, sau nimic
imagine() {
	local f
	for f in "$OUT"/backup-*.img; do
		[ "$(sum "$f")" = "$1" ] && { echo "$f"; return; }
	done
}
# scrie <fișier> <partiție>
scrie() {
	py -I "$HERE/adb_stream.py" "$SERIAL" "$1" "dd of=$2 bs=1048576 2>&1" | tail -1
	sh_ "sync; blockdev --flushbufs $2"
}
permanenta() {
	py -I "$HERE/pack.py" check slot "$1" | tr -d '\r' >"$OUT/.actualizeaza.txt"
	grep -q ' mylan.permanent=1$' "$OUT/.actualizeaza.txt" || die "$(basename "$1") nu are mylan.permanent=1"
	! grep -q 'fstab_suffix' "$OUT/.actualizeaza.txt" || die "$(basename "$1") folosește fstab-ul de probă"
	rm -f "$OUT/.actualizeaza.txt"
	[ "$(stat -c %s "$1")" = $MARIME ] || die "$(basename "$1") nu are mărimea partiției backup"
}
panou() {
	[ "$(adb -s "$SERIAL" get-state 2>/dev/null | tr -d '\r')" = device ] || die "panoul nu răspunde prin adb"
	if [ "$(sh_ id -u)" != 0 ]; then
		adb -s "$SERIAL" root >/dev/null
		sleep 2
		timeout 30 adb -s "$SERIAL" wait-for-device
		[ "$(sh_ id -u)" = 0 ] || die "adb nu a primit drepturi de root"
	fi
	[ "$(sh_ getprop ro.build.version.release)" = 17 ] && [ "$(sh_ getprop sys.boot_completed)" = 1 ] || die "Android 17 nu e pornit complet"
	grep -q 'mylan.permanent=1' <<<"$(sh_ cat /proc/cmdline)" || die "panoul nu rulează imaginea permanentă"
	grep -q "^$(sh_ "readlink -f /dev/block/by-name/userdata") " <<<"$(sh_ "grep ' /data ' /proc/mounts")" || die "/data nu e în userdata"
	[ "$(sh_ "blockdev --getsize64 $B")" = $MARIME ] || die "partiția backup are altă mărime"
	! grep -q "^$(sh_ "readlink -f $C") " <<<"$(sh_ cat /proc/mounts)" || die "cache e montată"
}
confirmat() {
	[ "$(sh_ "dd if=/dev/block/by-name/misc bs=512 skip=2046 count=1 2>/dev/null" | tr -d '\0')" = "MYLAN-TRIES=0" ] ||
		die "pornirea actuală nu e confirmată"
}
nume() { [ -n "$1" ] && basename "$1" || echo "necunoscută (nu e în out/)"; }

V=${1:-}
case "$V" in
"")
	sed -n '2,24p' "${BASH_SOURCE[0]}"
	exit 2
	;;
stare)
	panou
	slot=$(sh_ getprop ro.boot.mylan_slot)
	echo "pornit din:  ${slot:-backup (încărcător fără rezervă)}"
	echo "backup:      $(nume "$(imagine "$(suma_backup)")")"
	echo "rezervă:     $(nume "$(imagine "$(suma_rezerva)")")"
	;;
rezerva)
	[ "${MYLAN_ACORD:-}" = da ] || die "scrie copia de rezervă a sistemului: cere acordul, apoi MYLAN_ACORD=da"
	panou
	confirmat
	slot=$(sh_ getprop ro.boot.mylan_slot)
	[ -z "$slot" ] || [ "$slot" = backup ] || die "panoul a pornit din rezervă: imaginea din backup nu e dovedită, nu o copiez"
	BUNA=$(imagine "$(suma_backup)")
	[ -n "$BUNA" ] || die "imaginea din backup nu e în out/"
	permanenta "$BUNA"
	[ "$(suma_rezerva)" != "$(sum "$BUNA")" ] || { echo "rezerva e deja $(basename "$BUNA")"; exit 0; }
	echo "copiez $(basename "$BUNA") în rezerva din cache"
	scrie "$BUNA" $C
	[ "$(suma_rezerva)" = "$(sum "$BUNA")" ] || die "rezerva recitită diferit; backup e neatinsă. Rulează din nou."
	echo "rezervă: recitită, identică cu $(basename "$BUNA")"
	;;
repara)
	[ "${MYLAN_ACORD:-}" = da ] || die "scrie sistemul de pe panou: cere acordul, apoi MYLAN_ACORD=da"
	panou
	confirmat
	REZERVA=$(imagine "$(suma_rezerva)")
	[ -n "$REZERVA" ] || die "rezerva din cache nu e o imagine din out/; nu am ce copia"
	permanenta "$REZERVA"
	[ "$(suma_backup)" != "$(sum "$REZERVA")" ] || { echo "backup e deja $(basename "$REZERVA")"; exit 0; }
	[ -z "$(imagine "$(suma_backup)")" ] || die "backup conține o imagine întreagă ($(nume "$(imagine "$(suma_backup)")")); pentru schimbare: actualizeaza.sh <varianta>"
	echo "backup e stricată; scriu în ea imaginea din rezervă, $(basename "$REZERVA")"
	scrie "$REZERVA" $B
	[ "$(suma_backup)" = "$(sum "$REZERVA")" ] || die "backup recitită diferit; rezerva e neatinsă și pornește în continuare. Rulează din nou."
	echo "backup: recitită, identică cu $(basename "$REZERVA")"
	;;
*)
	[ "${MYLAN_ACORD:-}" = da ] || die "scrie sistemul de pe panou: cere acordul, apoi MYLAN_ACORD=da"
	NOUA=$OUT/backup-$V.img
	[ -f "$NOUA" ] && [ -f "$OUT/PROBA-$V-SHA256SUMS" ] || die "lipsește backup-$V.img sau PROBA-$V-SHA256SUMS"
	(cd "$OUT" && grep " \*backup-$V.img\$" "PROBA-$V-SHA256SUMS" | sha256sum -c --quiet -) || die "backup-$V.img s-a schimbat după verificare"
	permanenta "$NOUA"
	panou
	VECHE=$(imagine "$(suma_backup)")
	[ -n "$VECHE" ] || die "imaginea de pe panou nu e în out/; fără ea nu am ce pune la loc dacă scrierea eșuează"
	[ "$VECHE" != "$NOUA" ] || { echo "panoul are deja backup-$V.img"; exit 0; }
	REZERVA=$(imagine "$(suma_rezerva)")
	if [ -n "$REZERVA" ]; then
		echo "rezerva din cache: $(basename "$REZERVA") (rămâne neatinsă)"
	else
		echo "ATENȚIE: fără rezervă validă în cache; nu scoate cablul până la recitire"
	fi
	echo "pe panou: $(basename "$VECHE"); scriu backup-$V.img"
	scrie "$NOUA" $B
	if [ "$(suma_backup)" != "$(sum "$NOUA")" ]; then
		echo "recitire diferită; pun la loc $(basename "$VECHE")" >&2
		scrie "$VECHE" $B
		[ "$(suma_backup)" = "$(sum "$VECHE")" ] || die "backup nu conține o imagine întreagă; la repornire pornește rezerva, dacă există. Rulează din nou."
		die "backup-$V.img nu s-a scris corect; panoul a rămas pe $(basename "$VECHE")"
	fi
	echo "backup: recitită, identică cu backup-$V.img; repornesc"
	adb -s "$SERIAL" reboot
	;;
esac
