#!/bin/bash
# Pornește un kernel în QEMU cu ramoops așezat ca pe panou: în afara nodului de
# memorie, chiar înaintea lui. Arată ce spune kernelul și ce rămâne în zonă.
# ramoops.sh <Image> [parametri în plus]
K=$1; shift; cd /tmp
qemu-system-aarch64 -M virt,virtualization=on,gic-version=2,dtb-randomness=off,dumpdtb=v.dtb -cpu cortex-a35 -m 1024 -smp 4 -nographic >/dev/null 2>&1
dtc -q -I dtb -O dts v.dtb > v.dts
export MEM=${MEM:-0xe0000} PMSG=${PMSG:-0x40000}
python3 - <<'P'
import os,re
t=open("/tmp/v.dts").read()
t,n=re.subn(r"(memory@40000000 \{[^}]*reg = )<[^>]*>",r"\1<0x00 0x40200000 0x00 0x3fe00000>",t); assert n==1
node='''
	reserved-memory {
		#address-cells = <0x02>; #size-cells = <0x02>; ranges;
		ramoops@40110000 { compatible = "ramoops"; reg = <0x00 0x40110000 0x00 ${MEM:-0xe0000}>;
			record-size = <0x20000>; console-size = <0x80000>; pmsg-size = <${PMSG:-0x40000}>; ftrace-size = <0x00>; };
	};
'''
node=node.replace("${MEM:-0xe0000}",os.environ["MEM"]).replace("${PMSG:-0x40000}",os.environ["PMSG"]); i=t.rindex("};"); open("/tmp/v2.dts","w").write(t[:i]+node+t[i:])
P
dtc -q -I dts -O dtb v2.dts > v2.dtb
# zona e plină cu un jurnal vechi, ca pe panou
python3 -c '
import struct
b=bytearray(0xf0000); d=b"VECHI "*90000
struct.pack_into("<III",b,0x20000,0x43474244,0,0x80000-12); b[0x20000+12:0xa0000]=d[:0x80000-12]
open("/tmp/old.bin","wb").write(b)'
(sleep ${WAIT:-22}; echo 'pmemsave 0x40110000 0xf0000 "/tmp/z.bin"'; sleep 2; echo quit) |
	timeout 80 qemu-system-aarch64 -M virt,virtualization=on,gic-version=2 -cpu cortex-a35 -m 1024 -smp 4 -display none \
	-serial file:/tmp/ser.txt -monitor stdio -no-reboot -no-shutdown -dtb v2.dtb -kernel "$K" \
	-device loader,file=/tmp/old.bin,addr=0x40110000,force-raw=on \
	-append "console=ttyAMA0 panic=0 $*" >/dev/null 2>&1
grep -aiE "ramoops|pstore|persistent|Linux version|Kernel panic" ser.txt | cut -c1-200
python3 -c '
import struct
z=open("/tmp/z.bin","rb").read()
for n,o,l in (("dump",0,0x20000),("consola",0x20000,0x80000),("pmsg",0xa0000,0x50000)):
    s,a,b=struct.unpack_from("<III",z,o); print(n,hex(s),a,b,z[o+12:o+80]); 
t=z[0x2000c:0xa0000]; print("coada consolei:",t[max(0,struct.unpack_from("<I",z,0x20004)[0]-160):struct.unpack_from("<I",z,0x20004)[0]])'
