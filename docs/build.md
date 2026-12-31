# Building the images

Nothing here touches the panel. Everything is built in Docker; the work was done
on Windows with Docker Desktop and Git Bash, and the scripts expect that (`py` for
Python on the PC, `adb` in the path).

## What you need

- A **full backup of your own panel**, made before anything else (the base
  project has `scripts/backup-panel.sh` for it): a folder with `SHA256SUMS` and
  `partitions/<name>.img`. Keep a second copy on another disk. The backup contains
  your Wi-Fi password and whatever you were logged in to; never share it.
- The base project, [basilfx/NSPanel-Pro-Hacking](https://github.com/basilfx/NSPanel-Pro-Hacking),
  at commit `91b356d`, built as its own documentation describes. Later commits may
  work; `aosp/apply.py` stops if a place it has to change does not look as expected.
- The disk space and the patience an AOSP build asks for.

## Layout the scripts expect

| Name | What it is |
|---|---|
| Docker volume `nspanel17` | `/work/repo` = the base project's checkout (with the AOSP tree in `aosp/aosptree17`), `/work/loader` = the loader's build directory |
| image `nspanel-ack` | the base project's `kernel/Dockerfile` |
| image `nspanel-aosp` | the base project's `aosp/Dockerfile` |
| image `nspanel-test` | `test/Dockerfile` here (QEMU) |
| image `nspanel-rk` | `salvare/Dockerfile` here (rkdeveloptool) |
| image `nspanel-stres` | `stres/Dockerfile` here (cross compiler for the lab tools) |
| `out/` in this folder | every image, checksum list and log. Ignored by git. |

The scripts mount this folder in the containers as `/p`.

## Steps

1. **Change the device tree of the base project** (the AOSP one, not the kernel's):

   ```
   python3 aosp/apply.py <repo>/aosp/device-nspanel <your adbkey.pub>
   ```

   It adds the second fstab used during the trial (`fstab.nspanel_proba`, with
   /data in a logical partition inside `cache`), the boot-confirmation service
   (`init.mylan.rc`, `mylan_confirm.sh`) and your adb public key as
   `/product/etc/security/adb_keys`, so the panel accepts your PC from the first
   boot. Run twice, it changes nothing the second time.

2. **Build the kernel and Android** with the base project's `kernel/build.sh` and
   `aosp/build.sh`. For the touch fix, copy `kernel-patches/*.patch` into the base
   project's `kernel/patches/` first; `compileaza-kernel.sh` does that and rebuilds.

3. **Get the factory device tree** out of your backup:

   ```
   py pack.py stock-dtb <backup>/partitions/boot.img out/stock.dtb
   ```

   The loader image carries this device tree at the place where the factory
   U-Boot looks for it.

4. **Build the loader**, inside `nspanel-ack`, with the volume at `/work` and this
   folder at `/p`: `build-loader.sh` (see its header). It downloads Linux 6.18.63
   and checks its SHA-256, fetches WallView at commit `45099d5` for the patches
   and the configuration, builds busybox and kexec from Debian sources, and writes
   `out/recovery-mylan.img`. `NUME=v3 build-loader.sh ramdisk` writes
   `out/recovery-v3.img` without rebuilding the kernel. Version 3 is the one to use.

5. **Pack the Android images**: `impacheteaza.sh` writes `out/super-mylan.img`
   (for `stback`), `out/backup-mylan.img` (for `backup`) and `out/cache-proba.img`
   (for `cache`, trial stage), each padded to the size of its partition. It also
   renames the partition in the `super` metadata to `stback` (`super_mylan.py`):
   without that, Android's first-stage init waits ten seconds for a partition
   called `super` and panics.

6. **Make the variants** you intend to run:

   | Script | Result | What changes |
   |---|---|---|
   | `varianta-stabil.sh` | `backup-stabil.img` | rebuilt kernel (touch fix); `cpu-idle-states` removed from the four cores in the device tree |
   | `varianta-permanent.sh` | `backup-permanent.img` | command line only: `mylan.permanent=1`, no trial fstab |
   | `BAZA=permanent NUME=permanent200 limita-gpu.sh` | `backup-permanent200.img` | the 300 and 400 MHz GPU steps removed from the device tree |

   Each variant starts from an image that already ran on the panel and changes
   one thing, so that a failure points at that one thing.

7. **Test in QEMU before writing anything**: `test/test_loader.py` runs the loader
   through its scenarios (bad checksum, exhausted counter, spare copy…) on a disk
   with the panel's partition table; `test/test_android.py` boots Android 17 the
   same way and cuts the power, then checks that the partitions of the factory
   system are byte for byte what they were.

8. **Check the images and record their checksums.** `proba.sh` refuses to write
   until `out/PROBA-SHA256SUMS` exists, and that file is made by hand, after you
   have looked at what is inside the images (`pack.py check`, `super_parts.py`).

## What a built image contains

Your adb key and pieces of SONOFF's firmware taken from your backup. That is why
there are no images in this repository and why you should not publish yours.
