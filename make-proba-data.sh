#!/usr/bin/env bash
# Imaginea partiției cache (384 MiB) pentru probă, din două părți:
#   0-32 MiB    /cache pentru Android 8.1, cu exact opțiunile ext4 din fabrică
#   32-384 MiB  /data pentru Android 17 (zona logică data_proba)
set -euo pipefail
OUT=${1:-/p/out/cache-proba.img}
FEATURES=has_journal,ext_attr,resize_inode,dir_index,filetype,extent,64bit,flex_bg,sparse_super,large_file,huge_file,uninit_bg,dir_nlink,extra_isize
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
make_fs() { # fișier, etichetă, blocuri de 4 KiB
	mke2fs -q -t ext4 -b 4096 -L "$2" -E root_owner=0:0 -O none,$FEATURES "$1" "$3"
	want=$(echo "$FEATURES" | tr , '\n' | sort)
	have=$(dumpe2fs -h "$1" 2>/dev/null | sed -n 's/^Filesystem features: *//p' | tr ' ' '\n' | sort)
	[ "$want" = "$have" ] || { echo "opțiuni ext4 diferite: $have" >&2; exit 1; }
	e2fsck -fn "$1"
}
make_fs "$T/cache" cache 8192
make_fs "$T/data" proba 90112
cat "$T/cache" "$T/data" > "$OUT"
[ "$(stat -c %s "$OUT")" = 402653184 ]
