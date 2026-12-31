#!/usr/bin/env bash
# Solicită placa video a panoului, cu viteza limitată la <MHz> sau lăsată liberă.
#
#   placa-video.sh 200|300|400|480|liber [minute]     implicit 20
#
# Merge pe Android 17 și pe 8.1 (acolo cu driverul Mali al producătorului). `liber`
# nu schimbă nimic: driverul își alege singur viteza. MIN_MHZ=400 o ține de jos.
# ALIMENTAT=da ține domeniul de alimentare al plăcii video mereu pornit (doar pe
# Android 17, până la repornire): Panfrost nu îl mai oprește după 50 ms de pauză.
# Android 8.1 nu are watchdog pornit: dacă îngheață, se scoate din priză.
#
# Cere `adb root`. Deschide stres/gpu.html în Fully, servită de pe PC prin USB; nu
# schimbă adresa de start din Fully și nu scrie în partiții. Limita ține până la
# repornire. Scrie în out/placa-<MHz>-<ora>/: masuratori.csv (la 10 s), pagina.txt
# (cadrele, raportate de pagină), kernel.txt. Ieșire: 0 = a rezistat, 3 = a repornit,
# 4 = nu mai răspunde, 5 = prea cald, 1 = nu a pornit.
set -uo pipefail
export MSYS_NO_PATHCONV=1
cd "$(dirname "${BASH_SOURCE[0]}")"
. ./config.sh   # valorile tale: vezi config.example.env
S=$NSPANEL_SERIAL
MHZ=${1:-}
MIN=${2:-20}
TMAX=${TMAX:-90}
PORT=8099
G=/sys/class/devfreq/ff400000.gpu
case "$MHZ" in 200 | 300 | 400 | 480 | liber) ;; *) sed -n '2,18p' "$0"; exit 2 ;; esac
sh_() { timeout 15 adb -s $S shell "$@" </dev/null 2>/dev/null | tr -d '\r'; }

BOOT=$(sh_ cat /proc/sys/kernel/random/boot_id)
[ -n "$BOOT" ] || { echo "panoul nu răspunde"; exit 4; }
VER=$(sh_ getprop ro.build.version.release)
case "$VER" in 17 | 8.1.0) ;; *) echo "panoul nu rulează Android 17 sau 8.1"; exit 1 ;; esac
[ "$(sh_ id -u)" = 0 ] || { echo "cere întâi: adb -s $S root"; exit 1; }
if [ "$MHZ" != liber ]; then
	sh_ "echo ${MHZ}000000 >$G/max_freq"
	[ "$(sh_ cat $G/max_freq)" = "${MHZ}000000" ] || { echo "limita nu s-a pus: $(sh_ cat $G/max_freq)"; exit 1; }
fi
PW=/sys/devices/platform/ff400000.gpu/power
if [ "${ALIMENTAT:-}" = da ]; then
	[ "$VER" = 17 ] || { echo "ALIMENTAT=da doar pe Android 17"; exit 1; }
	sh_ "echo on >$PW/control"
	[ "$(sh_ cat $PW/control)" = on ] || { echo "alimentarea nu s-a fixat"; exit 1; }
fi
if [ -n "${MIN_MHZ:-}" ]; then
	sh_ "echo ${MIN_MHZ}000000 >$G/min_freq"
	[ "$(sh_ cat $G/min_freq)" = "${MIN_MHZ}000000" ] || { echo "minimul nu s-a pus: $(sh_ cat $G/min_freq)"; exit 1; }
fi

D=out/placa-$MHZ${MIN_MHZ:+-min$MIN_MHZ}${ALIMENTAT:+-alimentat}-a$VER-$(date +%Y%m%d-%H%M%S)
mkdir -p "$D"
py -I - "$PORT" stres/gpu.html "$D/pagina.txt" <<'PY' &
import http.server, sys, time, urllib.parse
port, page, log = int(sys.argv[1]), open(sys.argv[2], "rb").read(), open(sys.argv[3], "a", encoding="utf-8", buffering=1)
class H(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        path, _, q = self.path.partition("?")
        body = b""
        if path == "/log":
            log.write(time.strftime("%H:%M:%S ") + urllib.parse.unquote(q)[:200].replace("\n", " ") + "\n")
        elif path == "/gpu.html":
            body = page
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)
    def log_message(self, *a):
        pass
http.server.ThreadingHTTPServer(("127.0.0.1", port), H).serve_forever()
PY
W=$!
adb -s $S shell 'dmesg -w' </dev/null >"$D/kernel.txt" 2>&1 &
K=$!
trap 'kill $W $K 2>/dev/null' EXIT
sleep 2
adb -s $S reverse tcp:$PORT tcp:$PORT >/dev/null || { echo "adb reverse nu a mers"; exit 1; }
sh_ "am start -a android.intent.action.VIEW -d http://localhost:$PORT/gpu.html -n de.ozerov.fully/.MainActivity" >/dev/null
for _ in $(seq 15); do grep -q start "$D/pagina.txt" 2>/dev/null && break; sleep 2; done
grep start "$D/pagina.txt" || { echo "pagina nu a pornit; vezi $D"; exit 1; }

echo "ora,pornit_s,temp_mC,gpu_Hz,gpu_schimbari,cpu_pct,gpu_incarcare,alimentare,opriri" >"$D/masuratori.csv"
echo "$(date +%H:%M:%S) Android $VER, placa video: $MHZ${MIN_MHZ:+, minimum $MIN_MHZ MHz}${ALIMENTAT:+, mereu alimentată}, $MIN minute, în $D"
end=$(($(date +%s) + MIN * 60)); miss=0; n=0; pt=0; pb=0
while [ "$(date +%s)" -lt $end ]; do
	r=$(sh_ "cat /proc/sys/kernel/random/boot_id; cut -d. -f1 /proc/uptime; cat /sys/class/thermal/thermal_zone0/temp; cat $G/cur_freq; grep Total $G/trans_stat; head -1 /proc/stat; cat $G/load 2>/dev/null || echo -; cat $PW/runtime_status 2>/dev/null || echo -; cat $PW/runtime_suspended_time 2>/dev/null || echo -")
	if [ -z "$r" ]; then
		miss=$((miss + 1))
		[ $miss -ge 10 ] && { echo "$(date +%H:%M:%S) NU MAI RĂSPUNDE"; exit 4; }
		sleep 5; continue
	fi
	miss=0
	mapfile -t a <<<"$r"
	[ "${a[0]}" = "$BOOT" ] || { echo "$(date +%H:%M:%S) A REPORNIT: $(sh_ getprop ro.build.version.release); ultimul semn al paginii: $(tail -n 1 "$D/pagina.txt")"; exit 3; }
	read -r _ u ni s id io ir so st _ <<<"${a[5]}"
	t=$((u + ni + s + id + io + ir + so + st)); b=$((t - id - io)); cpu=
	[ $pt -gt 0 ] && [ $t -gt $pt ] && cpu=$(((b - pb) * 100 / (t - pt)))
	pt=$t; pb=$b
	line="$(date +%H:%M:%S),${a[1]},${a[2]},${a[3]},$(tr -dc 0-9 <<<"${a[4]}"),$cpu,${a[6]:-},${a[7]:-},${a[8]:-}"
	echo "$line" >>"$D/masuratori.csv"
	[ $((n % 12)) = 0 ] && echo "$line | $(tail -n 1 "$D/pagina.txt")"
	n=$((n + 1))
	[ "${a[2]}" -ge $((TMAX * 1000)) ] && { echo "OPRIT: ${a[2]} m°C"; exit 5; }
	sleep 10
done
echo "$(date +%H:%M:%S) A REZISTAT $MIN minute ($MHZ); $(sh_ "cat $G/trans_stat" | tr -s ' ' | tr '\n' '|')"
