#!/bin/bash
# Paznicul panoului (NSPanel Pro cu Android 17, vezi ../docs/guard.md).
#
# Rulează pe NUC. O dată la INTERVAL secunde întreabă panoul prin ADB pe Wi-Fi și
# publică în Mosquitto ce află; Home Assistant primește totul prin descoperire MQTT,
# ca un dispozitiv cu numele din NUME_PANOU. Paznicul doar citește: nu repornește și nu schimbă
# nimic pe panou. Singura excepție e „adb root”, o dată după fiecare pornire a
# panoului, fără de care jurnalul dinaintea resetării (pstore) nu poate fi citit.
#
#   <TEMA>/raspunde   ON / OFF                       la fiecare întrebare
#   <TEMA>/stare      {temperatura, dashboard, ...}  la fiecare răspuns
#   <TEMA>/pornire    {pornit_la, sursa, cauza, ...} păstrat (retained)
#   <TEMA>/eveniment  {titlu, mesaj, telefon, ...}   doar când se întâmplă ceva
#
# Panoul e căutat după adresa MAC, apoi recunoscut după numărul de serie: adresa IP
# vine de la DHCP și se poate schimba. Cheia ADB stă în /stare/.android și trebuie
# autorizată o dată pe panou (autorizeaza.sh, de pe PC).

set -u

: "${SERIE:?lipsește SERIE}" "${MAC:?lipsește MAC}" "${MQTT_USER:?}" "${MQTT_PASS:?}"
RETEA=${RETEA:-192.168.1}
PORT=${PORT:-5555}
MQTT_HOST=${MQTT_HOST:-127.0.0.1}
INTERVAL=${INTERVAL:-30}
TEMA=${TEMA:-nspanel}
# numele arătat în Home Assistant și în anunțuri; identificatorul din descoperirea MQTT
NUME_PANOU=${NUME_PANOU:-NSPanel Pro}
ID_PANOU=${ID_PANOU:-nspanel_pro}
STARE=${STARE:-/stare}
export HOME=$STARE
export ANDROID_ADB_SERVER_PORT=${ANDROID_ADB_SERVER_PORT:-5038}

mkdir -p "$STARE/.android" "$STARE/jurnale" "$STARE/.config"
umask 077
printf -- '-h %s\n-u %s\n-P %s\n-q 1\n' "$MQTT_HOST" "$MQTT_USER" "$MQTT_PASS" >"$STARE/.config/mosquitto_pub"
umask 022

say() { echo "$(date '+%Y-%m-%d %H:%M:%S') $*"; }
pub() { timeout 10 mosquitto_pub "$@" || say "MQTT: publicarea a eșuat ($*)"; }

# --- cheia ADB ---------------------------------------------------------------
if [ ! -s "$STARE/.android/adbkey" ]; then
	adb keygen "$STARE/.android/adbkey" >/dev/null 2>&1
	# ultimul câmp al cheii publice e numele arătat de Android în fereastra de autorizare
	sed -i 's/ [^ ]*$/ paznic@nuc/' "$STARE/.android/adbkey.pub"
	say "cheie ADB nouă; trebuie autorizată pe panou (autorizeaza.sh)"
fi

# --- descoperirea în Home Assistant -------------------------------------------
dispozitiv=$(jq -cn --arg id "$ID_PANOU" --arg n "$NUME_PANOU" \
	'{identifiers: [$id], name: $n, manufacturer: "SONOFF", model: "NSPanel Pro 86", sw_version: "Android 17 (mylan)"}')
descopera() { # componentă, id, restul configurației (JSON)
	jq -cn --argjson d "$dispozitiv" --argjson c "$3" --arg id "${ID_PANOU}_$2" \
		'$c + {unique_id: $id, device: $d}' |
		pub -r -t "homeassistant/$1/$ID_PANOU/$2/config" -s
}
anunta_entitatile() {
	descopera binary_sensor raspunde "{\"name\":\"Răspunde\",\"device_class\":\"connectivity\",\"state_topic\":\"$TEMA/raspunde\",\"expire_after\":150}"
	descopera sensor pornit_la "{\"name\":\"Pornit la\",\"device_class\":\"timestamp\",\"state_topic\":\"$TEMA/pornire\",\"value_template\":\"{{ value_json.pornit_la }}\"}"
	descopera sensor sursa "{\"name\":\"Sursa pornirii\",\"icon\":\"mdi:harddisk\",\"state_topic\":\"$TEMA/pornire\",\"value_template\":\"{{ {'backup': 'backup', 'cache': 'rezervă'}.get(value_json.sursa, value_json.sursa) }}\"}"
	descopera sensor cauza "{\"name\":\"Cauza repornirii\",\"icon\":\"mdi:restart-alert\",\"state_topic\":\"$TEMA/pornire\",\"value_template\":\"{{ value_json.cauza }}\",\"json_attributes_topic\":\"$TEMA/pornire\",\"json_attributes_template\":\"{{ {'detaliu': value_json.detaliu} | tojson }}\"}"
	descopera sensor temperatura "{\"name\":\"Temperatură\",\"device_class\":\"temperature\",\"unit_of_measurement\":\"°C\",\"state_class\":\"measurement\",\"suggested_display_precision\":0,\"state_topic\":\"$TEMA/stare\",\"value_template\":\"{{ value_json.temperatura }}\",\"expire_after\":150}"
	descopera binary_sensor dashboard "{\"name\":\"Dashboardul pe ecran\",\"icon\":\"mdi:monitor-dashboard\",\"state_topic\":\"$TEMA/stare\",\"value_template\":\"{{ value_json.dashboard }}\",\"expire_after\":150}"
}

# --- legătura cu panoul --------------------------------------------------------
tinta=""
panou() { timeout 20 adb -s "$tinta" shell "$@" 2>/dev/null | tr -d '\r'; }

incearca() { # adresă IP: conectează și verifică numărul de serie
	local t="$1:$PORT" s
	timeout 8 adb connect "$t" >/dev/null 2>&1
	s=$(timeout 8 adb -s "$t" shell getprop ro.serialno 2>/dev/null | tr -d '\r\n')
	if [ "$s" = "$SERIE" ]; then
		tinta=$t
		[ "$(cat "$STARE/adresa" 2>/dev/null)" = "$1" ] || { echo "$1" >"$STARE/adresa"; say "panoul e la $1"; }
		return 0
	fi
	timeout 5 adb devices 2>/dev/null | grep -q "^$t[[:space:]]*unauthorized" && neautorizat=1
	timeout 5 adb disconnect "$t" >/dev/null 2>&1
	return 1
}

dupa_mac() { ip neigh show | awk -v m="$MAC" 'tolower($5) == tolower(m) && $1 ~ /^[0-9.]+$/ { print $1 }' | head -1; }

maturat_la=0
cauta() {
	local ip vechi i
	tinta=""
	vechi=$(cat "$STARE/adresa" 2>/dev/null)
	[ -n "$vechi" ] && incearca "$vechi" && return 0
	ip=$(dupa_mac)
	[ -n "$ip" ] && [ "$ip" != "$vechi" ] && incearca "$ip" && return 0
	# Trezește tabela de vecini, cel mult o dată la 90 s: câte o încercare de
	# conectare la fiecare adresă. Doar adresa cu MAC-ul panoului primește apoi
	# „adb connect”, ca nicio altă gazdă cu portul 5555 deschis să nu vadă cheia.
	[ $(($(date +%s) - maturat_la)) -ge 90 ] || return 1
	maturat_la=$(date +%s)
	for i in $(seq 1 254); do
		(timeout 1 bash -c "</dev/tcp/$RETEA.$i/$PORT" 2>/dev/null) &
	done
	wait
	ip=$(dupa_mac)
	[ -n "$ip" ] && [ "$ip" != "$vechi" ] && incearca "$ip" && return 0
	return 1
}

# --- cauza repornirii ------------------------------------------------------------
# Jurnalul kernelului dinaintea resetării rămâne în memorie (pstore), dacă panoul
# nu a rămas fără curent.
citeste_pstore() {
	if [ "$(panou id -u)" != 0 ]; then
		timeout 15 adb -s "$tinta" root >/dev/null 2>&1
		sleep 4
		timeout 8 adb connect "$tinta" >/dev/null 2>&1
		sleep 1
	fi
	[ "$(panou id -u)" = 0 ] || return 1
	panou 'if [ -e /sys/fs/pstore/console-ramoops-0 ]; then cat /sys/fs/pstore/console-ramoops-0; else echo MYLAN-PSTORE-GOL; fi'
}

cod="" cauza="" detaliu=""
clasifica() { # $1 = fișierul cu jurnalul
	local coada
	coada=$(tail -n 80 "$1")
	detaliu=""
	if grep -q 'MYLAN-PSTORE-GOL' "$1"; then
		cod=curent cauza="pană de curent"
	elif grep -q 'Kernel panic' <<<"$coada"; then
		cod=panica cauza="panică a kernelului"
		detaliu=$(grep 'Kernel panic' <<<"$coada" | tail -1)
	elif tail -n 25 <<<"$coada" | grep -Eq 'reboot: (Restarting system|Power down)'; then
		cod=ceruta cauza="repornire cerută"
		detaliu=$(grep -E 'reboot: (Restarting system|Power down)' <<<"$coada" | tail -1)
	else
		cod=watchdog cauza="resetare de watchdog (înghețare)"
		detaliu=$(grep -v '^[[:space:]]*$' <<<"$coada" | tail -1)
	fi
	# fără marcajul de timp al kernelului, cel mult 160 de caractere
	detaliu=$(sed -E 's/^\[[^]]*\](\[[^]]*\])? ?//' <<<"$detaliu" | cut -c1-160)
}

eveniment() { # tip, telefon (true/false), titlu, mesaj
	say "eveniment: $3 | $4"
	jq -cn --arg tip "$1" --argjson telefon "$2" --arg titlu "$3" --arg mesaj "$4" \
		'{tip: $tip, telefon: $telefon, titlu: $titlu, mesaj: $mesaj}' |
		pub -t "$TEMA/eveniment" -s
}

pornire_noua() { # $1 = boot_id, $2 = uptime (s), $3 = sursa
	local prima=nu f acum pornit_la ora nume_sursa telefon mesaj
	[ -s "$STARE/boot_id" ] || prima=da
	acum=$(date +%s)
	f="$STARE/jurnale/$(date +%Y%m%d-%H%M%S).txt"
	if citeste_pstore >"$f.tmp" && [ -s "$f.tmp" ]; then
		clasifica "$f.tmp"
		mv "$f.tmp" "${f%.txt}-$cod.txt"
	else
		rm -f "$f.tmp"
		cod=necunoscuta cauza="necunoscută" detaliu="jurnalul dinaintea repornirii nu a putut fi citit"
	fi
	ls -1t "$STARE/jurnale"/*.txt 2>/dev/null | tail -n +41 | xargs -r rm -f

	pornit_la=$(date -u -d "@$((acum - ${2%.*}))" +%Y-%m-%dT%H:%M:%S+00:00)
	ora=$(date -d "@$((acum - ${2%.*}))" +%H:%M)
	jq -cn --arg p "$pornit_la" --arg s "$3" --arg c "$cauza" --arg cod "$cod" --arg d "$detaliu" \
		'{pornit_la: $p, sursa: $s, cauza: $c, cod: $cod, detaliu: $d}' >"$STARE/pornire.json"
	pub -r -t "$TEMA/pornire" -f "$STARE/pornire.json"
	echo "$1" >"$STARE/boot_id"
	echo 1 >"$STARE/interfata"
	say "pornire nouă: $ora, din $3, cauza: $cauza${detaliu:+ ($detaliu)}"
	[ $prima = da ] && return 0

	case $3 in backup) nume_sursa="copia obișnuită" ;; cache) nume_sursa="REZERVĂ" ;; *) nume_sursa=$3 ;; esac
	telefon=true
	[ "$cod" = ceruta ] && telefon=false
	mesaj="Cauza: $cauza. A pornit la $ora, din $nume_sursa."
	[ -n "$detaliu" ] && [ "$cod" != ceruta ] && mesaj="$mesaj Ultimul rând din jurnal: $detaliu"
	if [ "$cod" = ceruta ]; then
		eveniment repornire $telefon "$NUME_PANOU a fost repornit" "$mesaj"
	else
		eveniment repornire $telefon "$NUME_PANOU a repornit singur" "$mesaj"
	fi
	if [ "$3" = cache ]; then
		eveniment rezerva true "$NUME_PANOU a pornit din rezervă" \
			"Copia obișnuită a sistemului (backup) e stricată sau nu a pornit de trei ori la rând. Panoul merge, dar a rămas cu o singură copie bună. De reparat de pe PC: actualizeaza.sh repara."
	fi
}

# --- bucla -----------------------------------------------------------------------
say "paznicul pornește: seria $SERIE, MAC $MAC, o întrebare la $INTERVAL s"
adb start-server >/dev/null 2>&1
anunta_entitatile
[ -s "$STARE/pornire.json" ] && pub -r -t "$TEMA/pornire" -f "$STARE/pornire.json"

# O cheie neautorizată face Android să arate pe ecranul panoului fereastra
# „Permiteți depanarea?” la fiecare încercare; de aceea, după două refuzuri la
# rând, paznicul mai încearcă doar o dată pe oră.
esecuri=0 cautat_la=0 pauza=0 neautorizat=0 refuzuri=0
while :; do
	if [ -z "$tinta" ] && [ $(($(date +%s) - cautat_la)) -ge $pauza ]; then
		cautat_la=$(date +%s)
		neautorizat=0
		pauza=0
		if cauta; then
			refuzuri=0
		elif [ $neautorizat = 1 ]; then
			refuzuri=$((refuzuri + 1))
			pauza=120
			if [ $refuzuri -ge 2 ]; then
				[ $refuzuri -gt 2 ] || say "panoul refuză cheia paznicului; trebuie autorizată (autorizeaza.sh). Mai încerc o dată pe oră."
				pauza=3600
			fi
		fi
	fi

	raspuns=""
	[ -n "$tinta" ] && raspuns=$(panou 'echo B=$(cat /proc/sys/kernel/random/boot_id)
echo U=$(cut -d" " -f1 /proc/uptime)
echo S=$(getprop ro.boot.mylan_slot)
echo T=$(cat /sys/class/thermal/thermal_zone0/temp)
echo I=$(getprop sys.system_server.start_count)
echo C=$(getprop sys.boot_completed)
echo F=$(dumpsys activity activities 2>/dev/null | grep topResumedActivity | head -1)')
	B=$(sed -n 's/^B=//p' <<<"$raspuns")
	if [[ $B =~ ^[0-9a-f-]{36}$ ]]; then
		esecuri=0
		U=$(sed -n 's/^U=//p' <<<"$raspuns")
		[[ $U =~ ^[0-9]+(\.[0-9]+)?$ ]] || U=0
		S=$(sed -n 's/^S=//p' <<<"$raspuns")
		T=$(sed -n 's/^T=//p' <<<"$raspuns")
		I=$(sed -n 's/^I=//p' <<<"$raspuns")
		C=$(sed -n 's/^C=//p' <<<"$raspuns")
		F=$(sed -n 's/^F=//p' <<<"$raspuns")
		[ -n "$S" ] || S=necunoscuta
		pub -t "$TEMA/raspunde" -m ON

		[ "$B" = "$(cat "$STARE/boot_id" 2>/dev/null)" ] || pornire_noua "$B" "$U" "$S"

		# interfața Android repornită fără repornirea kernelului
		if [[ $I =~ ^[0-9]+$ ]]; then
			vechi=$(cat "$STARE/interfata" 2>/dev/null)
			if [[ $vechi =~ ^[0-9]+$ ]] && [ "$I" -gt "$vechi" ]; then
				eveniment interfata true "$NUME_PANOU: interfața a repornit" \
					"Android și-a repornit singur interfața (a $I-a pornire de la ultima repornire a panoului). Kernelul nu a repornit."
			fi
			echo "$I" >"$STARE/interfata"
		fi

		dash=OFF
		[[ $F == *de.ozerov.fully* ]] && dash=ON
		# până nu s-a terminat pornirea nu judecăm ce e pe ecran
		[ "$C" = 1 ] || dash=ON
		[[ $T =~ ^[0-9]+$ ]] || T=0
		jq -cn --argjson t "$T" --arg d "$dash" --argjson u "${U%.*}" \
			'{temperatura: (($t / 100 | round) / 10), dashboard: $d, uptime: $u}' |
			pub -t "$TEMA/stare" -s
	else
		esecuri=$((esecuri + 1))
		if [ $esecuri -ge 2 ]; then
			pub -t "$TEMA/raspunde" -m OFF
			[ $esecuri -eq 2 ] && say "panoul nu răspunde"
			[ -n "$tinta" ] && timeout 5 adb disconnect "$tinta" >/dev/null 2>&1
			tinta=""
		fi
	fi
	sleep "$INTERVAL"
done
