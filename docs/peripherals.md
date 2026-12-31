# Speaker, microphones and the Zigbee radio

What was checked under Android 17 on 31 December, with which script, and what
was not. Everything here runs from the PC through adb. Nothing is installed on
the panel: tools are copied to `/dev`, which is RAM, and are gone after a restart.

In short: the speaker plays, the two digital microphones hear a person next to
the panel, and the Zigbee radio forms a network. No Zigbee device was paired, no
sound went through Android's own audio path, and the panel does not understand
speech.

## Sound

### What is on the board

| ALSA card | What it is | Used for |
|---|---|---|
| 0, `NSPanel Pro` | RK817 codec | the speaker. `Playback Mux` = `SPK`, `Master Playback Volume` 255 (the maximum), as the image leaves them. Its two capture channels read exact digital zero |
| 1, `NSPanel Pro PDM` | four PDM channels, 16 kHz | the microphones, on channels 2 and 3. Channel 1 is the reference for echo cancelling |

Android agrees: it declares `AUDIO_DEVICE_OUT_SPEAKER` and
`AUDIO_DEVICE_IN_BUILTIN_MIC`, and `ro.vendor.audio.primary.mic.inputs` is `[2,3]`.

The Android 17 image has no `tinymix`, `tinyplay` or `tinycap`. `sunet/build.sh`
builds them as static arm64 programs from `external/tinyalsa` in the AOSP tree,
with the same Docker image as the stress tools.

### Scripts

```
sunet/build.sh            build the tinyalsa tools into out/
py sunet/ton.py [-24]     make the test tones in out/sunet/ (level in dBFS)
sunet.sh pregateste       copy tools and tones to /dev on the panel
sunet.sh stare            mixer, what the cards can do, what Android declares   (silent)
sunet.sh deschide         open each input for one second, keep nothing          (silent)
sunet.sh difuzor          1 kHz for 3 s, straight to the codec                  (audible)
sunet.sh android          a notification sound, through Android                 (audible)
sunet.sh microfon [s]     record s seconds on both cards                        (records)
sunet.sh bucla            the speaker plays, the microphones listen; verdict    (audible)
sunet.sh curata           remove everything from the panel
```

`sunet/analizeaza.py` reads a recording: level per channel and per second, and,
with `--ton 1000` or `--trepte`, whether a tone stands out of the background by
more than 20 dB.

The mixer is never changed. Loudness is chosen in the file that is played.

### A talking panel: `voce.sh`

```
voce.sh apel "text"            a two-note chime, then the voice
voce.sh spune "text"           the voice only
voce.sh intreaba "text" [s]    the voice, a beep, then s seconds of listening
```

The voice is synthesised on the PC with Windows' own `System.Speech`, so this one
needs Windows and Git Bash; no outside service is involved. `sunet/apel.py` adds
the chime or the beep and sets the peak level (−6 dBFS by default).
`sunet/mono.py` turns the answer into a mono file from channels 2 and 3;
`sunet/palme.py` counts hand claps in it.

### What was measured

**Quiet room, 6 seconds.**

| Channel | Level | |
|---|---|---|
| PDM 0 | −75.7 dBFS | |
| PDM 1 | −79.1 dBFS | reference |
| PDM 2 | −76.5 dBFS | microphone |
| PDM 3 | −75.2 dBFS | microphone |
| RK817 0 and 1 | exact zero | not connected, or the capture path is off |

Channels 2 and 3 correlate with each other at +0.87 and every other pair at
0.00: they hear the same room. On opening, channels 2 and 3 start with a click
up to full scale that dies out in about 160 ms; the scripts skip the first
0.3 s.

**Speaker.** A 16-second announcement (chime, then a synthesised voice, peak
−6 dBFS) was played with `tinyplay` on card 0. The person in the room heard it.
How loud it is was not measured.

**A voice next to the panel.** After a spoken prompt and a beep, a one-second
answer read −38 to −51 dBFS in 100 ms windows, against a background of
−75 dBFS. It appeared on channels 2 and 3 only (−46.2 and −46.5 dBFS over two
seconds); channels 0 and 1 stayed at −84 and −83 dBFS.

**Hand claps.** About 25 in five seconds, 0.2 s apart, peaks from −20 to
−45 dBFS. The counter is rough: it found three "claps" in the spoken answer, and
the first one it reports may be the tail of the opening click.

### Not tested

- Playback and recording **through Android** (audioserver and the audio HAL):
  `sunet.sh android` was written and never run. Everything above goes straight
  to ALSA.
- `sunet.sh bucla`, the speaker-to-microphone loop, and with it any idea of
  frequency response or distortion.
- Echo cancelling, and what the reference channel carries while the speaker plays.
- Speech recognition. The panel hears a voice; nothing here understands it.
- The quality of the recorded voice. Nobody listened to the files critically.

### Mind the recordings

`out/sunet/` fills with recordings of the room the panel is in. `out/` is in
`.gitignore`. Delete them when you are done, or run with `STERGE=1`.

## Zigbee radio

The radio is an EFR32MG21 on `/dev/ttyS5`, 115200 baud, no flow control,
speaking EZSP over ASH. `zigbee/ezsp.py` is a small client for it in plain
Python: it talks to the adb server on the PC, and on the panel only `stty` and
two `cat` processes run, as root, for as long as the connection is open.

```
py zigbee/ezsp.py stare             does the radio answer? versions, address, configuration
py zigbee/ezsp.py ecou [N]          N echo frames over the serial link (default 200)
py zigbee/ezsp.py energie [PASSES]  noise on channels 11 to 26
py zigbee/ezsp.py retele            Zigbee networks heard from where the panel is
py zigbee/ezsp.py tot               the four above, in turn
py zigbee/ezsp.py memorie           does the radio remember a network?
py zigbee/ezsp.py retea [SECONDS]   trial network: joining open for SECONDS, then torn down
```

The first five change nothing in the radio. `memorie` starts the stack with
whatever is stored. **`retea` writes to the radio's memory**: it forms a new
network (channel from `CANAL`, default 20; random PAN id and network key), prints
who joins, and leaves the network at the end. It refuses if the radio already
remembers a network, unless `FORTEAZA=1`. A device you pair to this trial network
drops out of the network it was in and has to be paired there again.

### What was measured

| Check | Result |
|---|---|
| Reset and version | ASH RST / RSTACK; EZSP 8; EmberZNet 6.10.1.0 build 216, the factory firmware |
| Serial link | 270 echo frames, no errors, 34 ms median round trip (through adb over Wi-Fi) |
| Networks heard | one: the house's own Zigbee network, channel 11, −60 dBm, LQI 160 |
| Stored network | none (`0x93`, not joined) |
| Trial network | formed on channel 20 as coordinator, joining open for 8 s, left cleanly; "no network" again afterwards |

Energy scan, from the panel's temporary spot:

| Zigbee channels | Level | |
|---|---|---|
| 11–12 | −64 to −63 dBm | |
| 13–15 | −40 to −39 dBm | source not identified |
| 16–18 | −62 to −59 dBm | |
| 19–20 | −55 to −50 dBm | |
| 21–24 | −22 to −14 dBm | the panel's own Wi-Fi, on Wi-Fi channel 11, a few centimetres away |
| 25–26 | −48 to −43 dBm | |

The radio and the Wi-Fi chip share one small board. A Zigbee network on this
panel belongs on a channel far from the Wi-Fi channel the panel itself uses.

### Not tested

- **Pairing a device.** The join window was opened with nothing trying to join.
  The handlers that print joins and incoming messages have never seen one.
- Any traffic at all beyond beacons: no ZCL, no binding, no routing.
- The radio as a coordinator for Zigbee2MQTT or ZHA (a serial bridge from the
  panel to another machine), or with router firmware. Those are choices, not
  facts about this panel, and none was made.
- Whether Zigbee traffic and the panel's Wi-Fi disturb each other in use.
