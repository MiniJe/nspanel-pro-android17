#!/usr/bin/env bash
# Panoul vorbește și ascultă: voce sintetizată pe PC, redată pe difuzor, răspuns
# înregistrat cu microfoanele digitale.
#
#   voce.sh apel "text"             semnal de apel din două note, apoi vocea
#   voce.sh spune "text"            doar vocea
#   voce.sh intreaba "text" [s]     vocea, un bip, apoi ascultă s secunde (implicit 7)
#
# Vocea: System.Speech din Windows (VOCE, implicit „Microsoft Zira Desktop”, engleză),
# deci scriptul merge doar pe Windows, din Git Bash.
# Sinteza se face pe PC, fără niciun serviciu din afară. VARF = tăria, în dBFS (implicit -6).
# Cere uneltele din /dev (sunet.sh pregateste). Răspunsul ajunge în out/sunet/ pe PC:
# raspuns-ORA-pdm.wav (cele 4 canale, brut) și raspuns-ORA.wav (vocea, mono, amplificată).
# Sunt sunetul din cameră: nu se publică, se șterg de mână.
set -uo pipefail
export MSYS_NO_PATHCONV=1
cd "$(dirname "${BASH_SOURCE[0]}")"
. ./config.sh   # valorile tale: vezi config.example.env
P=$NSPANEL_SERIAL
O=out/sunet
ORA=$(date +%Y%m%d-%H%M%S)
VOCE=${VOCE:-Microsoft Zira Desktop}
VARF=${VARF:--6}
root() { timeout "${T:-40}" adb -s "$P" shell "su 0 sh -c '$1'" </dev/null 2>&1 | tr -d '\r'; }

sinteza() {	# text → $O/voce-tmp.wav, 48 kHz stereo 16 biți
	TEXT="$1" OUT="$(cygpath -w "$PWD/$O/voce-tmp.wav")" VOCE="$VOCE" powershell.exe -NoProfile -Command '
		Add-Type -AssemblyName System.Speech
		$f = New-Object System.Speech.AudioFormat.SpeechAudioFormatInfo(48000, [System.Speech.AudioFormat.AudioBitsPerSample]::Sixteen, [System.Speech.AudioFormat.AudioChannel]::Stereo)
		$s = New-Object System.Speech.Synthesis.SpeechSynthesizer
		$s.SelectVoice($env:VOCE); $s.Rate = -1
		$s.SetOutputToWaveFile($env:OUT, $f); $s.Speak($env:TEXT); $s.Dispose()'
}
trimite() {	# mod (apel|simplu|bip)
	py sunet/apel.py $O/voce-tmp.wav $O/voce-gata.wav "$VARF" "$1" >/dev/null || exit 1
	py adb_stream.py "$P" $O/voce-gata.wav "su 0 sh -c 'cat > /dev/voce.wav'" >/dev/null || exit 1
}

[ $# -ge 2 ] || { sed -n '2,14p' "$0" | sed 's/^# \{0,1\}//'; exit 1; }
case "$P" in *:*) timeout 20 adb connect "$P" >/dev/null 2>&1 ;; esac
mkdir -p $O
sinteza "$2"
case "$1" in
apel)  trimite apel;   root '/dev/tinyplay /dev/voce.wav -D 0 -d 0 >/dev/null; echo redat, cod=$?' ;;
spune) trimite simplu; root '/dev/tinyplay /dev/voce.wav -D 0 -d 0 >/dev/null; echo redat, cod=$?' ;;
intreaba)
	S=${3:-7}
	trimite bip
	T=$((S + 40)) root "/dev/tinyplay /dev/voce.wav -D 0 -d 0 >/dev/null; /dev/tinycap /dev/raspuns.wav -D 1 -d 0 -c 4 -r 16000 -b 16 -T $S >/dev/null 2>&1; echo ascultat, cod=\$?"
	timeout 60 adb -s "$P" exec-out su 0 cat /dev/raspuns.wav > $O/raspuns-$ORA-pdm.wav
	root 'rm -f /dev/raspuns.wav'
	py sunet/mono.py $O/raspuns-$ORA-pdm.wav $O/raspuns-$ORA.wav
	echo "răspunsul: $O/raspuns-$ORA.wav"
	;;
*) echo "comandă necunoscută: $1"; exit 1 ;;
esac
