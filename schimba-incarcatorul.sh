#!/usr/bin/env bash
# Schimbă încărcătorul din `recovery` pe panoul cu instalare permanentă, din
# Android 17 pornit.   schimba-incarcatorul.sh <imagine din out/>   (cere MYLAN_ACORD=da)
#
# Regula (WallView, incidentul din 2026-11-11): cât timp comanda de pornire e în
# misc, U-Boot își ia arborele de dispozitive din `recovery`; un `recovery` scris pe
# jumătate ar lăsa atunci panoul fără modul Loader. De aceea ordinea e:
#   1. comanda ștearsă din misc (pornire-automata.sh nu)
#   2. `recovery` scris și recitit; dacă recitirea diferă, se pune la loc cel vechi
#   3. comanda scrisă la loc, numai cu un încărcător verificat în `recovery`
# Între 1 și 3 (circa 20 s) panoul nu trebuie să rămână fără curent: ar porni
# Android 8.1, care se oprește la logo, iar ieșirea ar fi butonul BOOT (cu un
# încărcător de telefon pornește `recovery` o dată; cu PC-ul intră în modul Loader).
set -euo pipefail
export MSYS_NO_PATHCONV=1

. "$(dirname "${BASH_SOURCE[0]}")/config.sh"   # valorile tale: vezi config.example.env
SERIAL=$NSPANEL_SERIAL
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && (pwd -W 2>/dev/null || pwd))
OUT=$HERE/out
R=/dev/block/by-name/recovery

die() { echo "OPRIT: $*" >&2; exit 1; }
sh_() { adb -s "$SERIAL" shell "$@" </dev/null | tr -d '\r'; }
sum() { sha256sum "$1" | cut -d' ' -f1; }
pe_panou() { sh_ "sha256sum $R" | cut -d' ' -f1; }
scrie() {
	py -I "$HERE/adb_stream.py" "$SERIAL" "$1" "dd of=$R bs=1048576 2>&1" | tail -1
	sh_ "sync; blockdev --flushbufs $R"
}

[ -n "${1:-}" ] || { sed -n '2,13p' "${BASH_SOURCE[0]}"; exit 2; }
[ "${MYLAN_ACORD:-}" = da ] || die "scrie încărcătorul de care depinde pornirea: cere acordul, apoi MYLAN_ACORD=da"
NOU=$OUT/$1
[ -f "$NOU" ] || die "lipsește out/$1"
verificare=$(py -I "$HERE/pack.py" check loader "$NOU" --stock-dtb "$OUT/stock.dtb")
echo "${verificare%%$'\n'*}"
[ "$(adb -s "$SERIAL" get-state 2>/dev/null | tr -d '\r')" = device ] || die "panoul nu răspunde prin adb"
[ "$(sh_ id -u)" = 0 ] || { adb -s "$SERIAL" root >/dev/null; sleep 2; timeout 30 adb -s "$SERIAL" wait-for-device; }
[ "$(sh_ id -u)" = 0 ] || die "adb nu a primit drepturi de root"
[ "$(stat -c %s "$NOU")" = "$(sh_ "blockdev --getsize64 $R")" ] || die "$1 nu are mărimea partiției recovery"
acum=$(pe_panou)
VECHI=
for f in "$OUT"/recovery-*.img; do [ "$(sum "$f")" = "$acum" ] && VECHI=$f; done
[ -n "$VECHI" ] || die "încărcătorul de pe panou nu e în out/; nu am ce pune la loc dacă scrierea eșuează"
[ "$VECHI" != "$NOU" ] || { echo "panoul are deja $1"; exit 0; }
py -I "$HERE/pack.py" check loader "$VECHI" --stock-dtb "$OUT/stock.dtb" >/dev/null
stare=$(RECOVERY=$(basename "$VECHI") bash "$HERE/pornire-automata.sh" stare)
grep -q 'pornire automată în Android 17' <<<"$stare" || die "comanda de pornire nu e scrisă; starea nu e cea așteptată"
grep -q 'MYLAN-TRIES=0' <<<"$stare" || die "pornirea actuală nu e confirmată"

echo "== pe panou: $(basename "$VECHI"); NU scoate cablul până la mesajul final"
# Fără conducte închise devreme (head, grep -q) de aici încolo: cu pipefail ar opri
# scriptul între ștergerea comenzii și scrierea ei la loc (s-a întâmplat pe 2026-12-29).
MYLAN_ACORD=da bash "$HERE/pornire-automata.sh" nu >/dev/null || die "comanda nu s-a putut șterge; nu am scris nimic în recovery"
echo "comanda de pornire ștearsă"
set +e
BUN=$NOU
scrie "$NOU"
if [ "$(pe_panou)" != "$(sum "$NOU")" ]; then
	echo "recitire diferită; pun la loc $(basename "$VECHI")" >&2
	BUN=$VECHI
	scrie "$VECHI"
	[ "$(pe_panou)" = "$(sum "$VECHI")" ] || BUN=
fi
if [ -z "$BUN" ]; then
	echo "OPRIT: recovery nu conține un încărcător întreg, iar comanda e ștearsă." >&2
	echo "NU reporni și NU scoate cablul; rulează din nou scriptul." >&2
	exit 1
fi
echo "recovery: recitită, identică cu $(basename "$BUN")"
armare=$(RECOVERY=$(basename "$BUN") MYLAN_ACORD=da bash "$HERE/pornire-automata.sh" da 2>&1)
rc=$?
grep -v -E '^  linia|^loader:|^slot:' <<<"$armare"
if [ $rc != 0 ]; then
	echo "OPRIT: comanda de pornire NU s-a scris la loc. NU scoate cablul; rulează:" >&2
	echo "  RECOVERY=$(basename "$BUN") MYLAN_ACORD=da bash pornire-automata.sh da" >&2
	exit 1
fi
[ "$BUN" = "$NOU" ] || die "$1 nu s-a scris corect; panoul a rămas pe $(basename "$VECHI")"
echo "== gata: încărcătorul e $1, comanda de pornire e scrisă la loc"
