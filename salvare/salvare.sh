#!/usr/bin/env bash
# Calea de salvare a panoului prin modul Loader (butonul BOOT ținut la conectarea
# cablului USB la PC). Probată în citire pe 2026-12-29. Acest script NU scrie nimic.
#
#   salvare.sh ataseaza     dă panoul din modul Loader mașinii Linux a Docker (usbipd-win)
#   salvare.sh stare        ce vede rkdeveloptool: cipul, memoria, tabela de partiții
#   salvare.sh compara      citește recovery, backup și zonele de pornire din fabrică
#                           și le compară cu out/ și cu copia panoului
#   salvare.sh reporneste   repornește panoul (iese din modul Loader)
#
# Cerințe pe PC: Docker Desktop, imaginea nspanel-rk (docker build -t nspanel-rk salvare),
# usbipd-win cu regula AutoBind pentru 2207:330d (README, „Calea de salvare”).
# Scrierea se face de mână, cu comenzile din README, numai la nevoie.
set -euo pipefail
export MSYS_NO_PATHCONV=1
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && (pwd -W 2>/dev/null || pwd))
. "$(dirname "${BASH_SOURCE[0]}")/../config.sh"   # valorile tale: vezi config.example.env
COPIE=${NSPANEL_BACKUP:?pune NSPANEL_BACKUP în config.env}
USBIPD="/c/Program Files/usbipd-win/usbipd.exe"
RK=(docker run --rm --privileged -v /dev/bus/usb:/dev/bus/usb -v "$HERE/out:/out:ro" -v "$COPIE/partitions:/b:ro" nspanel-rk)
# Imaginile care trebuie să fie pe panou; se schimbă odată cu actualizeaza.sh.
INCARCATOR=${INCARCATOR:-recovery-v3.img}
SISTEM=${SISTEM:-backup-permanent200.img}

case "${1:-}" in
ataseaza)
	"$USBIPD" list | grep -i '2207:330d' || { echo "OPRIT: panoul nu e în modul Loader (BOOT ținut la conectare)" >&2; exit 1; }
	"$USBIPD" attach --wsl --hardware-id 2207:330d 2>&1 | grep -v 'Firewall check' || true
	sleep 3
	"${RK[@]}" rkdeveloptool list
	;;
stare)
	"${RK[@]}" sh -c 'rkdeveloptool list; rkdeveloptool read-chip-info; rkdeveloptool read-flash-info; rkdeveloptool list-partitions'
	;;
compara)
	"${RK[@]}" bash -c '
cd /tmp
cmpr() {
	rkdeveloptool read-partition $1 $1.bin >/dev/null 2>&1 || { echo "$1: citire eșuată"; return; }
	[ "$(sha256sum < $1.bin)" = "$(sha256sum < $2)" ] && r=IDENTICĂ || r=DIFERĂ
	echo "$1: $r cu $(basename $2)"; rm -f $1.bin
}
cmpr recovery /out/'"$INCARCATOR"'
cmpr backup /out/'"$SISTEM"'
# rezerva: primii 117440512 octeți din cache (sectorul 573440)
rkdeveloptool read 573440 117440512 rezerva.bin >/dev/null 2>&1 &&
	{ [ "$(sha256sum < rezerva.bin)" = "$(sha256sum < /out/'"$SISTEM"')" ] && echo "rezerva din cache: IDENTICĂ cu '"$SISTEM"'" || echo "rezerva din cache: DIFERĂ de '"$SISTEM"'"; rm -f rezerva.bin; } ||
	echo "rezerva din cache: citire eșuată"
for p in uboot trust resource kernel boot; do cmpr $p /b/$p.img; done
rkdeveloptool read 32768 32768 misc.bin >/dev/null 2>&1
echo "comanda din misc: [$(dd if=misc.bin bs=2048 skip=8 count=1 2>/dev/null | tr -d "\0")]"'
	;;
reporneste)
	"${RK[@]}" rkdeveloptool reset
	;;
*)
	sed -n '2,14p' "${BASH_SOURCE[0]}"
	exit 2
	;;
esac
