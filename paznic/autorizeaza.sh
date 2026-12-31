#!/bin/bash
# Autorizează pe panou cheia ADB a paznicului de pe NUC (paznic.sh).
#
# Se rulează de pe PC, a cărui cheie e în imaginea sistemului și nu expiră. Merge
# prin USB sau prin Wi-Fi (PANOU=<adresa panoului>:5555). E nevoie de el o singură dată
# și apoi doar dacă Android a uitat cheia: după o ștergere a datelor sau dacă
# paznicul nu s-a conectat deloc mai mult de șapte zile.
#
#   bash autorizeaza.sh          adaugă cheia, dacă lipsește
#   bash autorizeaza.sh stare    doar arată ce chei sunt autorizate
#   bash autorizeaza.sh scoate   scoate cheia paznicului (îi ia accesul)
set -u
export MSYS_NO_PATHCONV=1
. "$(dirname "${BASH_SOURCE[0]}")/../config.sh"   # valorile tale: vezi config.example.env
PANOU=${PANOU:-$NSPANEL_SERIAL}
NUC=${NUC:-${GUARD_HOST:?pune GUARD_HOST în config.env (utilizator@gazdă)}}
CHEIE_SSH=${CHEIE_SSH:-${GUARD_SSH_KEY:?pune GUARD_SSH_KEY în config.env}}
# dosarul paznicului pe gazda lui (acolo unde stau docker-compose.yml și stare/)
DOSAR=${GUARD_DIR:-'~/panou-paznic'}
FISIER=/data/misc/adb/adb_keys
NUME=paznic@nuc

a() { adb -s "$PANOU" "$@"; }
die() { echo "EROARE: $*" >&2; exit 1; }

[ "$(a get-state 2>/dev/null)" = device ] || die "panoul $PANOU nu e conectat prin ADB"
if [ "$(a shell id -u | tr -d '\r')" != 0 ]; then
	a root >/dev/null 2>&1
	sleep 3
	a wait-for-device
fi
[ "$(a shell id -u | tr -d '\r')" = 0 ] || die "nu am obținut root pe panou"

chei() { a shell "cat $FISIER 2>/dev/null" | tr -d '\r' | awk 'NF { print "  " $NF " (" length($1) " caractere)" }'; }

case ${1:-adauga} in
stare)
	echo "Chei în $FISIER (cheia PC-ului e separat, în imaginea sistemului):"
	chei
	;;
scoate)
	a shell "[ -e $FISIER ] && grep -v ' $NUME\$' $FISIER > $FISIER.nou; cat $FISIER.nou > $FISIER; rm -f $FISIER.nou"
	echo "Scoasă. Au rămas:"; chei
	;;
adauga)
	pub=$(ssh -i "$CHEIE_SSH" -o ConnectTimeout=8 "$NUC" "cat $DOSAR/stare/.android/adbkey.pub") ||
		die "nu pot citi cheia publică de pe NUC"
	[ "$(awk '{ print NF, $NF }' <<<"$pub")" = "2 $NUME" ] || die "cheia de pe NUC nu arată cum mă aștept"
	if a shell "grep -qF '${pub%% *}' $FISIER 2>/dev/null"; then
		echo "Cheia paznicului e deja autorizată."
	else
		a shell "echo '$pub' >> $FISIER && chown system:shell $FISIER && chmod 640 $FISIER && restorecon $FISIER" ||
			die "scrierea în $FISIER a eșuat"
		echo "Cheia paznicului a fost adăugată."
	fi
	a shell "ls -lZ $FISIER" | tr -d '\r'
	chei
	;;
*) die "folosire: autorizeaza.sh [stare|scoate]" ;;
esac
