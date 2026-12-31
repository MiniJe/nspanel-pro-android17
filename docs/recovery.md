# When it does not boot

## Never write these

`uboot`, `trust`, `resource`, `kernel`, `boot` and the partition table. Loader
mode itself depends on them. With `rkdeveloptool`, never use `erase-flash`,
`upgrade-loader` or `boot`.

And never write `recovery` while the command `boot-recovery` is in `misc`: clear
the command first, write, read back, then put the command in again.

## By situation, after the permanent install

| Situation | What happens, what to do |
|---|---|
| You want another Android 17 image | `actualizeaza.sh <variant>` from running Android 17 |
| The image is intact but Android 17 does not come up | after three tries the loader starts the spare from `cache`; adb usually answers even when boot is not complete |
| The image in `backup` is damaged | the loader starts the spare; then `actualizeaza.sh repara` rewrites `backup` from it |
| Both copies are damaged | the loader clears the command, U-Boot boots Android 8.1, which hangs at its logo. From there: Loader mode |
| Back to factory Android 8.1 | only through Loader mode, every partition from your backup; first the command cleared from `misc`, then `recovery`, then the rest. **Never done by us.** |

The panel does not show on screen that it booted from the spare. Check
`actualizeaza.sh stare` now and then, or let the guard tell you
([guard.md](guard.md)).

During the trial stage things are simpler: any ordinary reboot is Android 8.1, and
`proba.sh revino` puts the trial partitions back from the backup.

## Loader mode

Unplug the panel, hold the BOOT button on the board, connect USB to the PC. The
screen stays black and the PC sees a Rockchip device, `2207:330d`. This works with
the boot command present in `misc`; it was checked.

On Windows the tool runs in Docker:

- `docker build -t nspanel-rk salvare` gives `rkdeveloptool` from the Debian
  package.
- [usbipd-win](https://github.com/dorssel/usbipd-win) hands the USB device to
  Docker's Linux machine. One policy rule, added as administrator, covers only the
  panel in Loader mode:
  `usbipd policy add --effect Allow --operation AutoBind --hardware-id 2207:330d`

Then `salvare/salvare.sh ataseaza`, `stare`, `compara`, `reporneste`. The script
only reads: it reports the chip and the flash, reads `recovery` and `backup` whole
and compares them with the images in `out/`, compares the boot chain with your
backup, and checks that the boot command is in place.

What was tested, on 2026-12-29: chip reported as `PX30`, the known partition
table, `recovery` and `backup` read whole (about 6 MiB/s) and identical to the
images; `uboot`, `trust`, `resource`, `kernel` and `boot` identical to the factory
backup; `rkdeveloptool reset` rebooted the panel into Android 17.

## Writing through Loader mode: untested

**We never wrote anything this way.** What follows is what we would do, by hand,
from the same container
(`docker run --rm -it --privileged -v /dev/bus/usb:/dev/bus/usb -v <out>:/out:ro nspanel-rk bash`):

- both copies of the system damaged:
  `rkdeveloptool write-partition backup /out/<your image>`, read it back with
  `read-partition` and compare, then `reset`;
- the loader damaged: **first** clear the command
  (`head -c 32768 /dev/zero > z; rkdeveloptool write 32768 z`), then
  `write-partition recovery /out/recovery-v3.img`, read it back, then put the
  command in again (a 2048-byte file that starts with `boot-recovery`, written at
  sector 32768 + 32 = 32800).

The sector numbers are those of our panel's partition table. Check yours before
you rely on them.

## What we could not get back from

Nothing so far, but two incidents are worth knowing:

- After the first successful trial, Android 8.1 hung at its logo because Android
  17 had marked `cache` with `verity`. It was repaired over Wi-Fi adb from Android
  17 itself (`repara-cache.sh`), and the trial layout was changed so that it cannot
  happen again.
- Reading `/dev/mem` from factory Android 8.1 reboots the panel.
