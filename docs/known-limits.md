# Known limits

**Scope**

- One panel, NSPanel Pro 86, Gen 1. Nothing here was tried on the 120 mm model or
  on a second unit. Chips differ; ours may be more or less tolerant than yours.
- Six days of testing, 27 December to 1 January. The longest uninterrupted runs
  are 16 h 12 min open on a desk and 26 h 47 min assembled; both ended on
  purpose.
- Nearly all of it with the panel open on a desk, powered from a PC's USB port.
  Assembled, on mains, watched only over Wi-Fi: two nights and less than two days. That
  is not a long record.
- **Not yet in the wall.** The assembled panel sits at a temporary spot next to a
  computer monitor. Its place is a wall box, instead of a light switch, and
  nothing was measured there: a wall box is a tighter, warmer place and may be
  worse for Wi-Fi.
- Assembled, the panel ran about 4 °C warmer in the evening (average 72 °C,
  against 68 °C on the desk) and fell back to 68 °C late at night. With the CPU
  capped at 816 MHz it stayed at 59 to 60 °C through the next night
  ([guard.md](guard.md)). Room temperature was not measured.

**Not understood**

- Why deep CPU idle together with GPU activity freezes the chip. The fix is an
  avoidance. See [stability.md](stability.md).
- The first reboot, after 20 minutes, left no log at all.
- Wi-Fi link drops once the panel was assembled and moved to its temporary
  spot: four in the first seven hours, of 31 s, 12 min, 31 s and 7 min, then
  none for more than ten hours. During the longest ones the panel did not answer ping. Each ended with a
  new association to the same access point; neither the kernel log nor logcat
  says why the link went. Signal there read from -67 to -86 dBm at different
  hours, against -46 dBm on the desk. That spot is right next to a computer
  monitor; whether that matters has not been tested. The panel itself never
  restarted, but the guard cannot tell a dropped link from a frozen panel until
  the panel answers again.

**Not tested**

- Writing anything through Loader mode. If both copies of the system and the
  loader's fallback fail, the rescue path is reasoned, not proven.
- Going back to factory Android 8.1 after the permanent install.
- Updating over Wi-Fi adb instead of USB.
- A Zigbee device. The radio answers, scans and forms a trial network under
  Android 17 with its factory firmware, but nothing was ever paired to it and no
  Zigbee traffic was seen. See [peripherals.md](peripherals.md).
- Sound through Android. The speaker and the two microphones work when driven
  straight through ALSA from the PC; playback and recording through Android's
  own audio path, echo cancelling and the speaker-to-microphone loop were not
  tried. See [peripherals.md](peripherals.md).
- Bluetooth, the proximity and light sensors. Refer to the base project for
  what works there.
- Most of the published copies of `sunet.sh`, `voce.sh` and `zigbee/ezsp.py`.
  They differ from the ones that ran only in where they read the panel's
  address from, and in that form only the silent checks were run
  (`sunet.sh stare`, `sunet.sh deschide`, `ezsp.py stare`).
- The published version of the guard against a broker, and through a reboot of
  the panel. It ran against the panel for four minutes with publishing replaced
  by a stub ([guard.md](guard.md)).
- How the panel answers a touch, and how long the page takes to load, with the
  CPU capped at 816 MHz; more than one night at that setting
  ([guard.md](guard.md)).

**By design**

- The system image in `stback` exists once and cannot be replaced without a
  cable. Only kernel, ramdisk and device tree have a spare.
- The cores never sleep deeply and the GPU is pinned at 200 MHz. The panel draws
  more at idle and renders slower than it could.
- Nothing notices a browser page that hangs while the system is alive.
- The build is userdebug and adb is open on Wi-Fi with one accepted key. That
  suits a panel you need to reach without opening it; it is not what you want on
  an untrusted network.
- Scripts, comments and messages are in Romanian.
- `voce.sh` needs Windows: the voice comes from `System.Speech`.

**Housekeeping**

- The scripts carry the history of how they were used (`permanent.sh` ran once;
  `proba.sh` is only for the trial stage; the `porneste-*.sh` and `viteza-memorie.py`
  files belong to experiments that are over). They are published as a record.
- `out/` collects logs with your Wi-Fi name, the access points around you, your
  panel's MAC and serial, and your adb public key; `out/sunet/` collects
  recordings of the room the panel is in. It is in `.gitignore`. Keep it
  there.
