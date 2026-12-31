#!/system/bin/sh
# Rulează în Android 17, ca root, desprins de adb: pune o zonă `cache` curată,
# pe care Android 8.1 o poate monta, apoi repornește panoul în sistemul original.
# /data e chiar pe `cache`, deci întâi totul devine doar pentru citire.
Z=/dev/mylan-cache.img.gz
P=/dev/block/by-name/cache
[ "$(gzip -dc $Z | sha256sum | cut -d' ' -f1)" = "$1" ] || { echo "arhiva nu e intreaga"; exit 1; }
echo "arhiva verificata" > /dev/mylan-rezultat
sync
echo 1 > /proc/sys/kernel/sysrq
echo u > /proc/sysrq-trigger
sleep 3
grep -q ' /data ext4 ro' /proc/mounts || { echo "/data nu e doar pentru citire; nu scriu" >> /dev/mylan-rezultat; exit 1; }
gzip -dc $Z | dd of=$P bs=1048576 conv=fsync 2>> /dev/mylan-rezultat
sync
echo 3 > /proc/sys/vm/drop_caches
have=$(sha256sum $P | cut -d' ' -f1)
echo "recitit $have" >> /dev/mylan-rezultat
printf "MYLAN-REPARAT=%s" "$have" | dd of=/dev/block/by-name/misc bs=512 seek=2045 count=1 conv=sync,fsync,notrunc 2>/dev/null
# Diferențe mici sunt de așteptat (superblocul, cât Android 17 e pornit), dar opțiunea
# verity nu are voie să rămână: cu ea, Android 8.1 se blochează la logo.
if [ "$have" != "$1" ] && tune2fs -l $P | grep -q "features:.*verity"; then
	echo "verity a rămas; nu repornesc" >> /dev/mylan-rezultat
	exit 1
fi
sleep 2
echo b > /proc/sysrq-trigger
