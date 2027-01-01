# Timeline

Local time, December 2026. The panel sat open on a desk, on USB, until the
afternoon of 30 December.

## Before

A Home Assistant dashboard with animated cards was meant for a wall panel. On the
factory Android 8.1 (WebView 107) it worked but the animations kept the CPU at
about 70%. The owner also wanted the manufacturer's apps gone, for security and
privacy. Hence: a newer Android, without giving up the way back.

## 27 December: first boot

- Full backup of the panel.
- The plan: do not rewrite the partition table or `boot`, as the base project's
  install does. Keep the factory chain and start Android 17 from `recovery` with
  kexec, as WallView's notes suggest is possible.
- 21:52, 22:02: two attempts end back in Android 8.1 with no trace of Android 17.
- 22:11: a diagnostic kernel that logs to RAM from the first instant shows init
  waiting ten seconds for a partition called `super`, then panicking.
- 22:19: the `super` metadata gets the name `stback`. **Android 17 boots**, in 80
  seconds. The dashboard runs at about 33 frames per second with WebView 149.
- 22:40: after 20 minutes the panel reboots by itself. Android 8.1 then hangs at
  its logo: Android 17 had put the `verity` option on `cache`, which the factory
  kernel cannot mount. Repaired the same night over Wi-Fi adb, and the trial
  layout changed so that Android 17's data live in their own part of `cache`.

## 28 December: it boots, but it does not stay up

- 03:26: repaired images on the panel. Boot in 71 seconds. Going back to Android
  8.1 now works.
- 04:52: kernel panic after 85 minutes. All four cores at once, just after waking
  from idle.
- 08:05 to 13:19: with `cluster-sleep` disabled it lasts 5 h 15 min, then freezes
  without a trace. The hardware watchdog resets it.
- 14:05 to 15:34: memory tests at two DDR speeds. No error. The first panic gets
  an explanation (one flipped bit in one instruction) but not a cause.
- 15:38: another freeze, half an hour into a boot that had passed everything.
- 17:18 to 18:47: a heavy page keeps the GPU busy. Frozen after 11 minutes at
  400 MHz, after 26 at 300, not at all in 45 minutes at 200.
- Evening: factory against port, from the device trees, the data sheet and the
  drivers' sources. Factory Android 8.1 runs the same page for 45 minutes with the
  GPU at 480 MHz. So the hardware can do it.
- 19:59: with the GPU power domain forced on, a second panic, again on a core
  just woken from idle.
- 20:04: the test that separates things. Only WFI, GPU fixed at 400 MHz, same
  page: **45 minutes, no crash**, hotter than the runs that had died.
- 20:50: overnight run starts, dashboard, deep idle disabled.

## 29 December: stable, then permanent

- 04:39: after 7 h 48 min the owner touches the screen and the panel panics. A
  different bug: the touch driver reads past its buffer when the controller
  reports six touches.
- 04:46: new image on the panel. Kernel with the touch fix, device tree without
  the deep idle states. 13 of 13 loader scenarios pass in QEMU first.
- 04:51: palm on the screen. Log line, no reboot.
- 04:49 to 12:49: **eight hours**, nothing in the log.
- 13:10 to 13:55: the heavy page at 400 MHz for 45 minutes on the same boot. Peak
  83 °C.
- 16:00: step 1. The boot command goes into `misc`; the panel now starts Android
  17 at every power-on.
- 16:46: step 2. The owner agrees to erase the factory data. /data moves to
  `userdata` in 85 seconds. Android 8.1 can no longer boot.
- 17:00: at the owner's request the GPU is pinned at 200 MHz: "the panel is in
  no hurry".
- 17:00 to 17:30: step 3. Fully opens the dashboard by itself; the panel is logged
  in to Home Assistant with a non-administrator account.
- 17:40: Loader mode tried for real, reading only. Everything reads back as
  expected.
- 17:59: the script that replaces the loader stops right after clearing the boot
  command, because of `head -1` under `pipefail`. Nothing had been written yet.
  The command is back after 45 seconds, and the script is rewritten not to stop
  at that point again.
- 18:00: spare copy of the system in `cache`, loader version 3. Tested with a
  forced counter and with one corrupted byte in `backup`.
- 18:17: the watchdog. The notes had said the panel would need unplugging after a
  freeze. Wrong: the PX30 watchdog cannot be stopped, the kernel keeps feeding
  it, and a frozen kernel is reset in about 30 seconds. Tested.
- 21:00: the guard. Six kinds of event provoked on purpose, each with its
  notification.
- 21:27: the owner pulls the cable and puts it back. "Restarted by itself, cause:
  power cut", sixty seconds later.

## 30 December

- 08:09: the same boot as 21:27, 10 h 42 min. No restart, no alarm, clean kernel
  log, average 68.0 °C.
- 08:55 to 10:13: the panel's entities in Home Assistant go unavailable ten times.
  Not the panel: Home Assistant itself was being restarted. The boot id had not
  changed.
- 13:39: still the same boot, 16 h 12 min.
- 13:48: the cable comes out. The panel is assembled and put on mains, at a
  temporary spot next to a monitor; its wall box comes later. From here on there
  is no cable; everything is read over Wi-Fi.
- 14:16: it boots. The guard reports "restarted by itself, cause: power cut",
  which is what a move looks like from the outside.
- 15:31, 18:13, 20:18, 20:32: the Wi-Fi link drops, for 31 s, 12 min, 31 s and
  7 min. The two long ones raise the "panel does not answer" alarm after three
  minutes. Each time the panel comes back with the same boot id. Signal at the
  temporary spot: -77 to -86 dBm that evening, against -46 dBm on the desk.
- 19:11: a long reading session over adb (`top`, `dumpsys`, two log dumps) heats
  the panel by 5 to 7 °C, to 82.7 °C. Checks are kept short after that.

## 31 December

- 07:05: the same boot as 14:16, 16 h 48 min. No restart, no link drop since
  20:39, clean kernel log, nothing in pstore. Signal -67 dBm. Average
  temperature 72 °C until about 02:00, 68 °C after.
- 07:24: the Zigbee radio, through a small EZSP client written for the
  occasion. It answers, echoes 270 frames without an error, hears the house's
  Zigbee network, remembers none of its own, and forms and leaves a trial
  network. Channels 21 to 24 are drowned by the panel's own Wi-Fi.
- 07:33: the microphones, in a quiet room. Two of the four digital channels
  are the microphones; the codec's own inputs read zero.
- 16:43: the first sound from the speaker, a chime and a synthesised voice
  calling the panel's future user, who was standing next to it. It was heard.
- 16:46: the panel asks a question aloud and listens. A one-second answer
  comes back 30 dB above the room; then about 25 hand claps, which the panel
  counts and reports. It hears; it does not understand words.
- 16:57: the repository goes public.

- 17:03 to 17:12: unplugged on purpose and moved to another spot. The boot before
  it had run 26 h 47 min.
- 17:20: the guard also publishes GPU temperature and frequency, CPU load,
  Wi-Fi signal and link speed, free memory and screen brightness. The load
  reads a steady 44 %: the animated dashboard.
- 17:43 to 18:12: ten CPU frequency settings tried on the running panel, three
  minutes each. Capped at 816 MHz it runs 7 °C cooler and the animation keeps
  its 15 frames a second.
- 19:22: the cap is set by hand, for the night. 72.9 °C before, 62.9 °C four and
  a half minutes later.

## 1 January

- 09:11: the same boot, almost 14 hours with the cap. Never above 62.1 °C, no
  restart, no alarm.
- 09:37: the guard sets the cap itself, once after each boot.
- 09:43: the power cable is pulled and put back. The guard reports the power
  cut and sets the cap about 97 seconds after the kernel started. The boot
  before it had run 16 h 30 min.

## What those days taught

- Keep the factory boot chain and you keep the way out.
- Change one thing per image, starting from an image that already ran.
- Read back everything you write, before rebooting.
- A test that passes for 25 minutes says little about a fault that takes two
  hours on average.
- Notes go wrong. Two statements in our own notes turned out false (what the
  watchdog does; what caused the first reboot). Both were found by testing, not
  by rereading.
- A silent panel is not a dead panel. Four alarms in one evening were all the
  Wi-Fi link; the boot id is what tells a restart from a silence.
