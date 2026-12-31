# Installing

Two parts: a **trial** that can be undone, and a **permanent install** in three
steps that cannot. Do not skip the trial. On our panel the first image that booted
was not stable, and the trial is where that showed.

Every script that writes asks for consent through an environment variable
(`MYLAN_ACORD=da`; for erasing `userdata`, `MYLAN_STERGE_USERDATA=da`). The panel
is connected by USB, with adb as root on the factory Android 8.1 (the base
project explains how to get there).

## Trial: Android 17 on request, Android 8.1 by default

During the trial nothing boots Android 17 on its own. `adb reboot recovery` from
Android 8.1 starts the loader once; any ordinary reboot goes back to Android 8.1.

| Command | What it does |
|---|---|
| `proba.sh verifica` | checks the images, the backup and the panel; writes nothing |
| `proba.sh scrie` | writes `stback`, `cache`, `backup`, then `recovery`, reading each one back |
| `proba.sh porneste` | `adb reboot recovery`: one boot into Android 17 |
| `proba.sh reia` | boots Android 17 again, keeping its data (Wi-Fi, logins) |
| `proba.sh schimba` | writes `backup`, `recovery` and `misc` for another image variant (`VARIANTA=…`, `MHZ=…`) and boots it, keeping the data |
| `proba.sh jurnal` | fetches the loader's log from `misc` |
| `proba.sh revino` | restores the trial partitions from the backup |

`scrie` and `porneste` must happen in the same Android 8.1 session: at every boot
the factory system puts its own recovery back.

Where the data lives during the trial: Android 17 puts the ext4 option `verity`
on /data no matter what the fstab says, and the factory 4.4 kernel cannot mount
such a file system. The first trial used the whole of `cache` as /data, and
Android 8.1 then hung at its logo. Since then `cache` is split: the first 32 MiB
stay a `/cache` for Android 8.1, the remaining 352 MiB are a logical partition,
`data_proba`, used as /data by Android 17. With that split, going back to Android
8.1 worked every time, including after freezes and panics.

Watch it for hours before going further: `urmareste.sh [minutes]` records
temperature, CPU and GPU frequency and streams the logs to the PC. After a crash,
Android 8.1 comes back and the kernel log of the crash is still in pstore;
`citeste-jurnal.py` unpacks the part that Android 8.1 cannot.

## Permanent, step 1: boot Android 17 at every power-on

`pornire-automata.sh da` writes the command `boot-recovery` into `misc`. From then
on, power-on means loader, and loader means Android 17, as long as boots get
confirmed. After three unconfirmed boots the loader clears the command and the
panel is back in Android 8.1. `pornire-automata.sh nu` clears it by hand;
`stare` shows where things stand.

Still reversible: the data are in the trial area and Android 8.1 is intact.

Checked on the panel: a plain `adb reboot`, a power cut (USB cable pulled), the
counter forced to 3, and Loader mode with the command present.

## Permanent, step 2: /data moves to `userdata`

**From here Android 8.1 can no longer boot.** Its data are erased, and `userdata`
gets a file system its kernel cannot mount. `proba.sh` is of no use any more.

Before it: loader version 2 or later in `recovery` (an image marked
`mylan.permanent=1` is started however many unconfirmed boots there were;
otherwise three power cuts in a row would lead to an Android 8.1 that hangs), and
the permanent image built (`varianta-permanent.sh`).

| Command | What it does |
|---|---|
| `permanent.sh verifica` | checks the starting conditions, including both copies of the backup |
| `permanent.sh repetitie` | rehearses making /data read-only and checking it, then reboots |
| `MYLAN_STERGE_USERDATA=da permanent.sh muta` | discards `userdata`, writes the permanent image to `backup`, copies /data over, grows it, reboots |

The order inside `muta` is chosen so that an interruption always leaves something
that boots. On our panel it took 85 seconds.

Then, from running Android 17:

- `actualizeaza.sh rezerva` puts the spare copy of the system at the start of
  `cache`;
- `schimba-incarcatorul.sh recovery-v3.img` installs loader version 3, which knows
  about the spare.

## Permanent, step 3: the kiosk

None of this is scripted; it is a handful of adb commands and settings.

- Fully Kiosk Browser: `startURL` and `launchOnBoot` in its preferences, and
  `appops set de.ozerov.fully SYSTEM_ALERT_WINDOW allow` so that it may open itself
  from the background. A Fully stopped with `am force-stop` does not get the boot
  signal until it is opened once by hand. Editing its preferences file with
  `sed -i` drops the file's SELinux categories; restore them with `chcon`.
- Screen: `locksettings set-disabled true`, `stay_on_while_plugged_in` = 7.
- Home Assistant: log the panel in with an account that is not an administrator
  and is limited to the local network. During the trial ours was logged in as the
  owner; those sessions were revoked on the server, which also makes the tokens
  left in the panel's backups worthless.
- adb: the image is a userdebug build with `ro.adb.secure=1`. The only key it
  accepts is the one built in. We left adb open over Wi-Fi (port 5555) on purpose,
  because once the panel is closed it is the only way in without opening it again.
  The remaining risk: an unknown key makes Android ask on screen whether to allow
  it, and whoever can touch the screen can say yes.

## Updating later

Only the image in `backup` (kernel, ramdisk, device tree, command line) can be
replaced from running Android: `MYLAN_ACORD=da actualizeaza.sh <variant>` writes
it, reads it back and only then reboots. The spare stays the old one, so an image
that does not boot is replaced by the spare after three tries. Once the new image
has run for a while, `actualizeaza.sh rezerva` makes it the spare too. Never both
in the same boot.

`stback` (system, vendor…) cannot be updated this way. It would need Loader mode
and a cable.

All of this was done over USB. `actualizeaza.sh` over Wi-Fi adb should behave the
same, with the panel's address as `NSPANEL_SERIAL`, but it has not been tried.
