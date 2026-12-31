#!/usr/bin/env bash
# Probe pentru difuzorul și microfoanele panoului, prin adb (USB sau Wi-Fi).
#
#   sunet.sh pregateste     pune uneltele și tonurile în /dev (memoria RAM a panoului)
#   sunet.sh stare          reglajele plăcilor de sunet și ce declară Android; TĂCUT
#   sunet.sh deschide       deschide o secundă fiecare intrare, fără să păstreze nimic; TĂCUT
#   sunet.sh difuzor        ton de 1 kHz, 3 s, direct pe placa de sunet; SE AUDE
#   sunet.sh android        sunetul de notificare, prin Android (audioserver + HAL); SE AUDE
#   sunet.sh microfon [s]   înregistrează s secunde (implicit 6) pe ambele plăci; ÎNREGISTREAZĂ
#   sunet.sh bucla          difuzorul cântă, microfoanele ascultă; verdict automat; SE AUDE
#   sunet.sh curata         șterge uneltele și înregistrările de pe panou
#
# Înainte: sunet/build.sh (uneltele tinyalsa) și py sunet/ton.py (tonurile).
# Nimic nu se scrie în memoria permanentă a panoului: totul stă în /dev și dispare la
# repornire. Reglajele mixerului nu se schimbă (ieșirea e deja pe difuzor, la maximum),
# deci tăria se alege din fișierul de ton: py sunet/ton.py -30 pentru mai încet.
# Înregistrările ajung în out/sunet/ pe PC (dosar care nu se publică): sunt sunetul din
# cameră. Se șterg de mână sau cu STERGE=1 la rulare.
#
# Plăcile: 0 = codecul RK817 (difuzor; intrare analogică, 2 canale),
#          1 = microfoanele digitale PDM (4 canale; Android le folosește pe 2 și 3,
#              canalul 1 e referința pentru anularea ecoului).
# Ieșire: 0 = a mers, 3 = tonul nu s-a auzit pe niciun canal, 1 = proba nu a rulat.
set -uo pipefail
export MSYS_NO_PATHCONV=1
cd "$(dirname "${BASH_SOURCE[0]}")"
. ./config.sh   # valorile tale: vezi config.example.env
P=$NSPANEL_SERIAL
O=out/sunet
ORA=$(date +%Y%m%d-%H%M%S)
RATA_PDM=${RATA_PDM:-16000}
sh_() { timeout "${T:-30}" adb -s "$P" shell "$@" </dev/null 2>&1 | tr -d '\r'; }
root() { sh_ "su 0 sh -c '$1'"; }
trage() { timeout 60 adb -s "$P" exec-out su 0 cat "$1" > "$2"; }

case "$P" in *:*) timeout 20 adb connect "$P" >/dev/null 2>&1 ;; esac
[ -n "$(sh_ cat /proc/sys/kernel/random/boot_id)" ] || { echo "panoul nu răspunde"; exit 1; }
mkdir -p $O

are_unelte() {
	[ "$(root 'ls /dev/tinyplay /dev/tinycap /dev/tinymix /dev/ton-1k.wav /dev/trepte.wav 2>/dev/null | wc -l')" = 5 ] \
		|| { echo "lipsesc uneltele de pe panou: rulează întâi sunet.sh pregateste"; exit 1; }
}

case "${1:-}" in
pregateste)
	for t in tinymix tinypcminfo tinyplay tinycap; do
		[ -f out/$t ] || { echo "lipsește out/$t: rulează sunet/build.sh"; exit 1; }
		py adb_stream.py "$P" out/$t "su 0 sh -c 'cat > /dev/$t; chmod 755 /dev/$t'"
	done
	for w in ton-1k trepte; do
		[ -f $O/$w.wav ] || { echo "lipsește $O/$w.wav: rulează py sunet/ton.py"; exit 1; }
		py adb_stream.py "$P" $O/$w.wav "su 0 sh -c 'cat > /dev/$w.wav'"
	done
	root 'ls -l /dev/tiny* /dev/*.wav'
	;;
stare)
	are_unelte
	echo "== plăci"; sh_ 'cat /proc/asound/cards; cat /proc/asound/pcm'
	echo "== mixer, placa 0"; root '/dev/tinymix -D 0'
	echo "== ce poate placa 0"; root '/dev/tinypcminfo -D 0 -d 0' | grep -E "PCM|Rate|Channels|Format Name"
	echo "== ce poate placa 1"; root '/dev/tinypcminfo -D 1 -d 0' | grep -E "PCM in|Rate|Channels|Format Name"
	echo "== Android: microfonul declarat"; sh_ 'getprop | grep ro.vendor.audio'
	echo "== Android: intrări și ieșiri"
	sh_ 'dumpsys media.audio_policy | grep -oE "AUDIO_DEVICE_(IN|OUT)_[A-Z_]+" | sort -u'
	echo "== Android: volume (muzică, notificări)"
	sh_ 'cmd media_session volume --stream 3 --get | tail -1; cmd media_session volume --stream 5 --get | tail -1'
	echo "== Android: sunetul de notificare"; sh_ 'settings get system notification_sound; settings get global zen_mode'
	;;
deschide)
	are_unelte
	echo "placa 1 (PDM), 4 canale, $RATA_PDM Hz:"; root "/dev/tinycap /dev/null -D 1 -d 0 -c 4 -r $RATA_PDM -b 16 -T 1" | tail -2
	echo "placa 0 (RK817), 2 canale, 48000 Hz:"; root '/dev/tinycap /dev/null -D 0 -d 0 -c 2 -r 48000 -b 16 -T 1' | tail -2
	;;
difuzor)
	are_unelte
	echo "ton de 1 kHz, 3 secunde, acum:"
	root '/dev/tinyplay /dev/ton-1k.wav -D 0 -d 0' | tail -2
	;;
android)
	echo "starea ieșirii înainte: $(sh_ 'dumpsys media.audio_flinger | grep -m1 "Standby:"')"
	sh_ 'cmd notification post -S bigtext -t "Proba de sunet" proba_sunet "Sunetul de notificare, prin Android"' | tail -1
	sleep 1
	echo "starea ieșirii în timpul sunetului: $(sh_ 'dumpsys media.audio_flinger | grep -m1 "Standby:"')"
	echo "(„Standby: no” înseamnă că Android a deschis difuzorul. Notificarea rămâne în bara de sus;"
	echo " o șterge sunet.sh curata.)"
	;;
microfon)
	are_unelte
	S=${2:-6}
	echo "înregistrez $S secunde pe ambele plăci: liniște în prima jumătate, apoi vorbește sau bate din palme"
	T=$((S + 20)) root "/dev/tinycap /dev/mic-pdm.wav -D 1 -d 0 -c 4 -r $RATA_PDM -b 16 -T $S >/dev/null 2>&1 & /dev/tinycap /dev/mic-rk.wav -D 0 -d 0 -c 2 -r 48000 -b 16 -T $S >/dev/null 2>&1; wait"
	trage /dev/mic-pdm.wav $O/mic-pdm-$ORA.wav; trage /dev/mic-rk.wav $O/mic-rk-$ORA.wav
	root 'rm -f /dev/mic-pdm.wav /dev/mic-rk.wav'
	echo "== microfoanele digitale (PDM)"; py sunet/analizeaza.py $O/mic-pdm-$ORA.wav
	echo "== intrarea codecului RK817"; py sunet/analizeaza.py $O/mic-rk-$ORA.wav
	if [ "${STERGE:-}" = 1 ]; then rm -f $O/mic-pdm-$ORA.wav $O/mic-rk-$ORA.wav; echo "înregistrările au fost șterse"
	else echo "înregistrările: $O/mic-pdm-$ORA.wav, $O/mic-rk-$ORA.wav"; fi
	;;
bucla)
	are_unelte
	REZ=0
	for w in ton-1k trepte; do
		S=6; [ $w = trepte ] && S=8
		echo "== $w: difuzorul cântă, microfoanele ascultă"
		T=$((S + 20)) root "/dev/tinycap /dev/b-pdm.wav -D 1 -d 0 -c 4 -r $RATA_PDM -b 16 -T $S >/dev/null 2>&1 & /dev/tinycap /dev/b-rk.wav -D 0 -d 0 -c 2 -r 48000 -b 16 -T $S >/dev/null 2>&1 & sleep 0.3; /dev/tinyplay /dev/$w.wav -D 0 -d 0 >/dev/null 2>&1; wait"
		trage /dev/b-pdm.wav $O/bucla-$w-pdm-$ORA.wav; trage /dev/b-rk.wav $O/bucla-$w-rk-$ORA.wav
		root 'rm -f /dev/b-pdm.wav /dev/b-rk.wav'
		MOD="--ton 1000"; [ $w = trepte ] && MOD="--trepte"
		echo "-- microfoanele digitale (PDM)"; py sunet/analizeaza.py $O/bucla-$w-pdm-$ORA.wav $MOD || REZ=3
		echo "-- intrarea codecului RK817"; py sunet/analizeaza.py $O/bucla-$w-rk-$ORA.wav $MOD || true
		[ "${STERGE:-}" = 1 ] && rm -f $O/bucla-$w-pdm-$ORA.wav $O/bucla-$w-rk-$ORA.wav
	done
	[ $REZ = 0 ] && echo "VERDICT: tonul redat de difuzor a fost auzit de microfoanele digitale" \
		|| echo "VERDICT: cel puțin o probă nu a auzit tonul pe microfoanele digitale"
	exit $REZ
	;;
curata)
	root 'rm -f /dev/tinymix /dev/tinypcminfo /dev/tinyplay /dev/tinycap /dev/ton-1k.wav /dev/trepte.wav /dev/mic-*.wav /dev/b-*.wav; ls /dev/tiny* /dev/*.wav 2>/dev/null | wc -l'
	sh_ 'cmd notification cancel proba_sunet' >/dev/null
	echo "pe panou nu a rămas nimic; înregistrările de pe PC sunt în $O/ (se șterg de mână)"
	;;
*)
	sed -n '2,24p' "$0" | sed 's/^# \{0,1\}//'
	exit 1
	;;
esac
