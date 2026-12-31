#!/system/bin/sh
# Pornire reușită: contorul la zero și watchdogul închis. Scrie un singur
# sector din misc, niciodată comanda de pornire de la începutul partiției.
misc=/dev/block/by-name/misc
if [ -b "$misc" ]; then
    printf 'MYLAN-TRIES=0' | dd of="$misc" bs=512 seek=2046 count=1 conv=sync,fsync,notrunc 2>/dev/null
    log -t mylan "pornire confirmată: $(dd if="$misc" bs=512 skip=2046 count=1 2>/dev/null | tr -d '\0')"
else
    log -t mylan "fără misc, pornirea nu e confirmată"
fi
[ -e /dev/watchdog ] && echo V > /dev/watchdog && log -t mylan "watchdog închis"
