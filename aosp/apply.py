#!/usr/bin/env python3
"""Aplică modificările variantei în două etape peste aosp/device-nspanel.

apply.py <device-nspanel> <adbkey.pub>

Se oprește dacă un loc de modificat nu arată cum trebuie; rulat a doua oară,
nu schimbă nimic.
"""
import pathlib
import shutil
import sys

dev, key = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2])
here = pathlib.Path(__file__).parent
MARK = "mylan"


def once(path, old, new, count=1):
    text = path.read_text()
    if new in text:
        return
    if text.count(old) != count:
        sys.exit(f"{path}: aștept {count} × {old!r}, sunt {text.count(old)}")
    path.write_text(text.replace(old, new))


def append(path, text):
    if text not in path.read_text():
        path.write_text(path.read_text().rstrip("\n") + "\n\n" + text)


# Datele de probă stau în zona logică data_proba, adică partiția cache de la 32 MiB
# încolo (super_mylan.py). Primii 32 MiB rămân sistemul de fișiere al Android 8.1,
# pe care Android 17 nu îl deschide: pus direct pe cache, primea opțiunea `verity`
# (EnableMandatoryFlags din libfstab, oricare ar fi fstab-ul), iar kernelul 4.4 nu
# o mai monta și panoul rămânea la logo (2026-12-27). metadata nu are formattable.
swaps = {
    "/dev/block/by-name/userdata /data        ext4    noatime,nosuid,nodev,discard        wait,check,latemount,formattable,quota":
    "data_proba                  /data        ext4    noatime,nosuid,nodev,discard        wait,check,latemount,logical",
    "wait,check,formattable,first_stage_mount": "wait,check,first_stage_mount",
}
fstab = (dev / "fstab.nspanel").read_text()
for old, new in swaps.items():
    if fstab.count(old) != 1:
        sys.exit(f"fstab.nspanel: nu găsesc o singură dată {old!r}")
    fstab = fstab.replace(old, new)
rows = [r for r in fstab.splitlines() if r and not r.startswith("#")]
if any(w in r for r in rows for w in ("userdata", "formattable", "quota", "by-name/system", "by-name/cache")):
    sys.exit("fstab-ul de probă încă atinge partițiile sistemului original")
(dev / "fstab.nspanel_proba").write_text(
    "# Generat de apply.py din fstab.nspanel: /data în zona logică data_proba\n"
    "# (cache de la 32 MiB), ca datele sistemului original să rămână neatinse.\n"
    + "\n".join(rows) + "\n")

rc = dev / "init/init.nspanel.rc"
for old in ("mount_all /vendor/etc/fstab.${ro.hardware} --early",
            "mount_all /vendor/etc/fstab.${ro.hardware} --late",
            "swapon_all /vendor/etc/fstab.${ro.hardware}"):
    once(rc, old, old.replace("${ro.hardware}", "${ro.boot.fstab_suffix:-nspanel}"))

for name, where in (("init.mylan.rc", "init"), ("mylan_confirm.sh", "init")):
    shutil.copy(here / name, dev / where / name)

append(dev / "device.mk", """# Varianta în două etape (mylan): fstab-ul de probă și confirmarea pornirii.
PRODUCT_COPY_FILES += \\
    $(DEVICE_PATH)/fstab.nspanel_proba:$(TARGET_COPY_OUT_VENDOR)/etc/fstab.nspanel_proba \\
    $(DEVICE_PATH)/fstab.nspanel_proba:$(TARGET_COPY_OUT_VENDOR_RAMDISK)/first_stage_ramdisk/fstab.nspanel_proba \\
    $(DEVICE_PATH)/init/init.mylan.rc:$(TARGET_COPY_OUT_VENDOR)/etc/init/init.mylan.rc \\
    $(DEVICE_PATH)/init/mylan_confirm.sh:$(TARGET_COPY_OUT_VENDOR)/bin/mylan_confirm.sh
""")
append(dev / "sepolicy/vendor/file_contexts", """# mylan: la probă, /data stă pe partiția cache.
/dev/block/platform/ff390000\\.mmc/by-name/cache      u:object_r:userdata_block_device:s0
/dev/block/by-name/cache                             u:object_r:userdata_block_device:s0
""")

public = key.read_text().strip()
if len(public.split()) < 1 or len(public) < 500 or "PRIVATE" in public:
    sys.exit("cheia nu pare o cheie publică adb")
(dev / "adb_keys").write_text(public.split()[0] + " mylan-pc\n")
print("aplicat")
