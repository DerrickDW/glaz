# Brilliant Labs Halo

## Plain-language summary

Halo is Brilliant Labs' newer pair of glasses. Like Frame, it runs Lua and
talks over the same Bluetooth service, so the phone app already finds it.
Underneath, much is different:

- a different chip, running Zephyr;
- a small round colour screen that draws at once;
- a button, a speaker and two microphones;
- it loads only Lua source, not bytecode;
- firmware updates go over MCUmgr instead of Nordic DFU.

monkey-glaz is being built for Halo the way docs/DEVICES.md describes: each file
gets a Halo part next to its Frame one. The app's menu, top bar, taps and
sleep have one already, and so do a few simple modules. The phone finds
Halo, names it, and uploads to it the app and the apps that run there,
which are also all its Menu tab lists. It offers Halo no firmware, since
Frame's is never offered to Halo and the app has none for Halo yet. Tried in Brilliant Labs' Halo emulator and on physical Halo hardware
(upload/menu after the GATT 512 fix; see [HALO_PORT.md](HALO_PORT.md)).

Sources, cited below by these short names:

- **FW:** [halo-firmware](https://github.com/brilliantlabsAR/halo-firmware)
  at 8415ce0 (firmware 0.8.22, 2026-10-26). `M:` stands for
  `apps/halo/src/` in it.
- **docs:** Brilliant's documentation (`lab-frame-docs/halo/`).
- **[mkt]:** the product page,
  [brilliant.xyz](https://brilliant.xyz/products/halo).
- **Santos:** [valogen-eu/santos](https://gitlab.com/valogen-eu/santos),
  an iOS assistant that runs on Halo and Frame, worth studying for Halo.
  Its `HALO_TODO.md` and `CLAUDE.md` are field notes from real devices:
  - the break is `"interrupted"` on Halo and must be raised again from
    every pcall;
  - tap and button callbacks are set again after standby, a Lua restart
    and a reconnect;
  - uploads go one file at a time;
  - `require` has no cache.

Nothing here has been measured from monkey-glaz yet.

## Telling Halo from Frame

Both advertise the Lua service `7a230001-5475-a6a4-654c-8431f6ad49c4`, so
the scan in `flutter-glaz/lib/frame/link.dart` finds both. The advertised
name tells them apart:

| Advertised name | Model |
| --- | --- |
| `Frame 4F` | Frame |
| `Frame Update` | Frame's bootloader (no Lua service, never found by the scan) |
| `Halo 3C` | Halo: `"Halo %02X"` of one byte of its address (`M:ble_connection.c:303`) |

`GlassesModel.fromName` (`flutter-glaz/lib/frame/model.dart`) reads the
name, but only as a hint: it may be missing, or changed.

Once connected, the Lua service decides
([issue #6](https://github.com/antono/glaz/issues/6)). Only Halo's has
`7a230005-...`, its speaker's audio from the host (`HALO_AUDIO_TX_UUID`;
see Bluetooth below). `GlassesModel.fromGatt` reads the characteristics
frame_ble discovered on connecting, and they win over the name. When the
two disagree, the Log says so, and the model is kept after the link goes:
the glasses of last time.

Glasses that say neither, by name or by GATT, are taken for Frame, as every
pair was before. The Log's `up:` line says which model came up.

With Halo connected, the Glasses tab says that Halo support is new and
has been tried in the emulator only.

## Hardware

| | Halo | Source |
| --- | --- | --- |
| Chip | Alif Balletto B1: Cortex-M55, Ethos-U55 NPU, BLE 5.3 | FW `boards/arm/halo/halo_defconfig` |
| Memory | 1.5 MB internal SRAM and 7.5 MB external, both used by Lua | FW `applications/halo/LUA_RUNTIME.md` |
| Storage | MRAM: two 780 KB app slots; 128 KB LittleFS (`/lfs`) for files | FW `boards/arm/halo/halo.dts` |
| Display | Micro-OLED (GZOT VGA020); Lua draws a round 256x256, RGB888 | FW `halo.dts`; docs |
| Camera | PixArt PAG7982, global shutter, 640x480 | FW `halo.dts`; docs |
| Microphones | Two TDK T5838 (PDM), with wake on sound | FW `halo.dts` |
| Speaker | Bone conduction; fed over AUDIO RX or LE Audio | docs; FW `M:lua_speaker.c`, `M:ble_audio.c` |
| IMU | BMA580 accelerometer, with taps in hardware; QMC6308 compass; no gyroscope | FW `halo.dts` |
| Button | One, under the left arm | FW `halo.dts` |
| LED | One, white | FW `halo.dts` |
| Battery | 2 x 150 mAh; magnetic USB-C | docs |
| Battery life | "Up to 14 hours" | [mkt] |
| Weight | "Just over 40 g" | [mkt] |

The sources disagree on the panel. The firmware's binding says 320x240, the
docs say 640x480. Lua sees 256x256 either way.

## Bluetooth

The Lua service, from Halo's side (`M:../include/halo/ble_lua.h`,
`M:ble_lua.c`):

| UUID | | Use |
| --- | --- | --- |
| `7a230002-...` | write | Phone to Halo: REPL text, `0x01` + data, control bytes |
| `7a230003-...` | notify | Halo to phone: `print()` and `0x01` + data |
| `7a230004-...` | notify | Video. Unused, the docs say |
| `7a230005-...` | write | Phone to speaker: PCM or LC3 audio, past the Lua VM |
| `7a230006-...` | notify | Audio. Unused, the docs say; the microphone's data goes on `...0003` |

Frame has only `...0002` and `...0003`.

- **Encryption.** Every write and notify needs an encrypted link (Just
  Works bonding). Halo keeps 5 bonds and one connection at a time. Once
  bonded, it refuses new hosts unless its pairing window is open (5 s
  button hold).
- **MTU.** 23 until the host asks for more; the SDK asks for 517 on
  Android. `frame.bluetooth.max_length()` is the MTU less 1 (the `0x01`).
- **Control bytes.** `0x01` data, `0x02` reboot, `0x03` break, `0x04`
  reset (run `main.lua` again), `0x05` remove `main.lua` and reset, `0x06`
  leave the runtime, `0x07` remove every file.
- **REPL buffer.** A ring of 1 KB. A write that does not fit is refused
  (ATT error 0x11); a write without response is then lost without a word.
  While a script runs, REPL text is ignored, but `0x01` data still arrives.
- **Data buffer.** A ring of 4 KB, which `frame.bluetooth.receive_buffer_size()`
  can change.
- **Firmware updates.** SMP: service `8d53dc1d-1db7-4cd3-868b-8a527460aa84`,
  characteristic `da2e7828-fbce-4e01-ae9e-261174997c48`.

### LE Audio

Besides the Lua service, Halo is a standard LE Audio headset (FW
`M:ble_audio.c`, `CONFIG_HALO_BLE_AUDIO_*`): a BAP unicast server with
two sink ASEs (stereo, to the speaker) and one source (the microphone),
PACS, ASCS (`0x184E`), Volume Control (`0x1844`) and MICS; LC3 only, every
context type. There is no Classic Bluetooth: no A2DP, no HFP. Its class of
device says Wearable / Glasses (`0x000714`), not audio.

- Android pairs it as LE Audio on its own, makes it the active LE Audio
  device, and sends it media, calls and system sounds, like any LE Audio
  earbuds. The firmware takes the speaker and mic only while a stream is
  enabled (0.8.27); while it plays, `frame.speaker` and `frame.microphone`
  fail ("may be occupied by LE Audio").
- `frame.bluetooth.le_audio([on | {speaker=, mic=}])` (0.8.28) makes it
  unavailable per direction, without disconnecting; not saved.
  `frame.speaker.le_audio({budget=, gain=})` sets its loudness.
- It can wedge. On a Motorola razr ultra (Android 17, Qualcomm),
  2026-12-27, every stream failed for a while: Halo refused Config Codec on
  one of the two sink ASEs (Unspecified Error), accepted Enable on the
  other, and then the phone's controller could not create the CIS
  (`INVALID_LMP_OR_LL_PARAMETERS (0x1e)`), so Android released the stream
  (`adb logcat`, `bta/le_audio`). Android kept Halo as the active device
  all the same. Restarting Halo fixed it: media then streamed (MEDIA
  context, sink only, Halo's microphone left alone). monkey-glaz sets no
  connection or LE Audio parameters.

- The voice-assistant context it refuses, on the same phone, 2026-12-27,
  restarted or not: text to speech as `USAGE_ASSISTANT` (context VOICEA)
  got Config Codec answered with Unspecified Error (`0xe`) on sink ASE 1,
  ASE 2 released on Enable, then `UNSUPPORTED_CODEC_CONFIGURATION` for as
  long as the speech played, while music (MEDIA) streamed after the
  restart. Android kept routing the speech there, into nothing.

- It takes the speaker from Lua on every Enable, even one that then fails
  (`audio_datapath_claim` creates the sink datapath as LE Audio's;
  `audio_speaker_init` stops Lua's stream, which stays dead until
  `frame.speaker.start()` again). The same phone, 2026-12-27: SystemUI
  sounds routed to Halo kept Android enabling ASE 2 every 0.6 s (CIS
  creation failed, `INVALID_LMP_OR_LL_PARAMETERS`), and the Assistant's
  speech over AUDIO RX stopped after half a word; with LE Audio off for
  Halo in Android it played to the end.

monkey-glaz reads the Assistant's answers on Halo's speaker over AUDIO RX,
which it feeds itself; over LE Audio, as media (`USAGE_MEDIA`), only with
Headphones first on, or when LE Audio already holds the speaker (docs/PROTOCOL.md,
"Assistant"). While it plays, `glaz_speaker` turns LE Audio's speaker
direction off with `le_audio({speaker = false})`, so no Enable can take
it, and back on after.

## Lua: what differs from Frame

Lua 5.4.6, with `halo` as another name for `frame`. Loaded libraries:
base, coroutine, table, string, math, utf8, debug. No io, os or package.

| | Frame | Halo |
| --- | --- | --- |
| `require` | firmware's reads a byte at a time; monkey-glaz uses its own (docs/FRAME.md) | reads `/lfs/<name>.lua`, **text only: bytecode is refused**; caches nothing (`M:lua_file.c:486`) |
| Watchdog | 6 s, fed by Lua's hook | 5 s, fed by a thread of its own: a long load does not trip it |
| File names | from `/` | relative, under `/lfs` |
| File modes | `'read'`, `'write'`, `'append'` | the same work: only the first letter is read (`'r'`, `'w'`, `'a'`) |
| `f:read()` | a line, at most 512 bytes, the line break dropped | a line; `f:read(n)` gives n bytes |
| `display.text(s, x, y, ...)` | options table `{ color = 'NAME' }` | a number `0xRRGGBB`; a table or a name is an error |
| Drawing | back buffer: `show()` flips it, and the next is zeroed | at once; `show()` does nothing; `clear([color])` |
| Font | proportional; ours adds Cyrillic and emoji | Dogica and Dogica Bold, `set_font(id, size, scale)`, size a multiple of 8; printable ASCII only |
| More drawing | `bitmap` | also `bitmap` (palette offset and 16 named colours, as Frame), `char`, `line`, `rect`, `circle`, `polygon`, `set_pixel` |
| Size | none to ask | `display.width()` and `height()`: 256 |
| Brightness | `set_brightness(-2..2)` | the same, kept; also `brightness(0..100)` |
| Taps | the callback fires once per tap; monkey-glaz counts them | the callback gets `'single'`, `'double'` or `'triple'` |
| Button | none | `frame.button.single(f)`, `double(f)`, `long(f)` |
| Sleep | `frame.sleep()`; a tap wakes (our firmware) | `sleep()` drops Bluetooth and wakes on the button only; `standby()` keeps Bluetooth and wakes on a tap, the button or sound |
| Microphone | 8 kHz | `start{encoder = 'pcm' or 'lc3', sample_rate = 8000 or 16000, ...}`; `read(n)` does not wait |
| Speaker | none | `frame.speaker.start/play/stop`; `frame.sound.play` for effects |
| Camera | `camera.min`, auto exposure | `frame.camera.capture{resolution = 640, quality = ...}`, `image_ready()`, `read(n)`; no exposure control; a libmpix pipeline (`frame.camera.mpix`), set by `glaz_cam` before each capture as Noa does |
| FPGA | `frame.fpga_read`, `fpga_write` | none |
| Which device | `frame.HARDWARE_VERSION`: `'Frame'` | `'halo'` (monkey-glaz does not ask: see below) |
| Notifications | none | `frame.ancs`: an iPhone's, on the glasses |

monkey-glaz never asks which glasses it is on: the parts on them say so
(docs/DEVICES.md).

## Firmware, updates and recovery

- **System.** Zephyr, on Alif's fork. The bootloader is MCUboot.
- **Updates.** MCUmgr (SMP) over Bluetooth, to a bonded host. The image
  (`zephyr.signed.bin`, about 600 KB) gets one test boot and goes back to the
  old one if it fails before confirming. Releases are on
  [GitHub](https://github.com/brilliantlabsAR/halo-firmware/releases).
- **Recovery.**
  - With no bootable image, MCUboot waits for an image over Bluetooth by
    itself.
  - It can be forced: hold the button while connecting the charger for 10
    s or more. The LED blinks once a second. This erases `/lfs`, files and
    bonds alike, so forget Halo on the phone before pairing again.
  - It leaves after 2 minutes idle.
  - FW `applications/halo/FLASHING.md`.
- **Restart.** Hold the button, connect the charger, and let go within 10 s.
- **Not known.** The bootloader's advertised name.

## monkey-glaz on Halo

What has a Halo part (docs/DEVICES.md):

- **`glaz/glaz_boot.halo.lua`**, Halo's `main.lua`. It loads files as text,
  under Halo's file names, and shows "restarted" on Halo's screen.
- **`glaz.halo.lua`**, the app's display. It has five rows of 16 px text,
  30 px apart, around the middle where the circle is widest. Each row is
  centred and holds what fits the circle's width at its height: in
  Dogica 16 (`fit()`), 11 characters on the top and bottom rows, 13 or
  14 in the middle; more in the clean font or Dogica 8 ("Fonts"). Text
  that is longer is wrapped, each row to its own width (`D.wrap`), not
  cut: a module's text at the two spaces it parts what it says with
  first, then between words (never around ` = `, so `tap = ask` stays
  whole), a word too long for any row after a `-` in it if it has one;
  a module's text over more rows than it has moves up into the free ones
  above it (`D.rows`). A notification is wrapped the same way and shown
  five rows at a time, a page on by itself at Noa's pace (`D.notice`); a
  status row of a module that draws for itself goes on in the row under
  it (`D.status`). Only what is still left over after that ends in `..`.
  The phone wraps what it sends Halo -- Translate's log, a notification
  opened, Gemini's pages, Assistant's chat, Factchecker's checks -- to
  the narrowest row in the font Halo draws (11 characters of Dogica 16,
  23 of Dogica 8, 181 px of the clean font), where Frame gets lines as
  wide as its font draws them (`GlassesModel.line` in
  `lib/frame/model.dart`, `HaloText` in `lib/frame/halo_text.dart`). The menu's cursor is
  a bar behind its row's text (`D.cursor`), not a `>`, which takes a
  row's room; the modules that draw for themselves (Assistant,
  Factchecker, Translate) use these through `glaz_screen`. The menu
  keeps one row of room above and below the cursor as it scrolls
  (`layout.margin`), so the next item is always in sight. Fonts: see
  "Fonts" below; rows are laid out in px of the font they are drawn in.
  The picture can be moved by up to 50 each way for the wearer's eye
  (monkey-glaz > More > Settings > Display on the phone, `glaz.pan_x` and
  `glaz.pan_y` in `SETTINGS_SET`), with `display.set_pan` at start and
  on each change (`D.settings`; Frame's does nothing), and its usable HUD
  bounds scaled between 75% and 100% (`glaz.scale`) to keep the circle,
  top bar, icons and text rows inside the eye's sweet spot. **Calibrate on
  glasses** (`DisplayCalibrateScreen`) draws a live bounds target directly
  on Halo over `LUA_EVAL` (0 bytes of Halo flash) while dragging or nudging
  offset, scaling bounds, and switching fonts. Above the rows go the clock and battery (8 px)
  and the breadcrumb; below them, Frame's icons as bitmaps. Palette names
  become the same colours as numbers. Text is folded to printable ASCII.
  Colour: the menu row under the cursor sits on a bar with round ends
  (`D.cursor`), in the accent at half its brightness; the breadcrumb is in
  the accent; the battery level is green, yellow at 40% or less, red at
  15% or less; and a thin ring in the accent can go round the edge. The
  accent (sky blue unless picked) and the ring are set on the phone,
  monkey-glaz > More > Settings, and come as `glaz.accent` and `glaz.ring` in
  `SETTINGS_SET` (docs/PROTOCOL.md, "Settings").
  Every screen starts from `clear()`, since Halo keeps what was drawn.
  Taps come whole from Halo's firmware, `'single'`, `'double'` or
  `'triple'`, and go to the same gestures as Frame's counted ones. The
  temple button matches them, single / double → 1 / 2 taps, and a long
  press is the phone remote's Menu button: it shows or hides the menu,
  from any state, and never sleeps (three taps on the arm do, as on
  Frame). Sleep is `standby()`, which keeps Bluetooth and
  wakes on a tap or the button; `sleep()` would wake on the button only.
  Tap and button callbacks are set again after standby, as Santos does.
- **The clock of a press.** A single press of the button on a dark
  screen shows the time large and the battery under it for 5 s: a glance,
  not a tap. Under it, on one row, `85%` after a small glasses icon and
  `72%` after a phone icon (16x16 1-bit bitmaps in `glaz.halo.lua`, drawn
  with their level's colour as the palette, the glasses' RED when low;
  Lua stays ASCII, the bits are `\x` escapes): the phone sends its
  battery with the time (`CLOCK_SET`'s seventh byte, docs/PROTOCOL.md),
  again whenever the percent changes (`PhoneBattery.kt`,
  `services/phone_battery.dart`); from a phone that does not, or with the
  Clock service off, the glasses' level alone, unnamed (a 12-hour clock
  sends 255 there for a battery not known). Frame keeps the byte and
  shows nothing of it. With a 12-hour clock (the phone's More >
  Settings > Clock; `CLOCK_SET`'s flags, docs/PROTOCOL.md) the time is
  `1:37` and its `PM` on a row under it: `12:37 PM` in one line would not
  fit the circle at that size. The time is 32 px: at 40, `12:59` with its
  `PM` and both batteries under it sat high enough on the circle to lose
  its last digit (`D.fit`). The top bar shows `1:37` alone. The screen is dark two ways, and the
  press does the same in both:
  - *Away*: the menu or a module timed out (docs/PROTOCOL.md, "Activity")
    and the screen went blank, the phone still connected and the app
    running. This is what a dark Halo usually is: the app sleeps only
    with no phone for a minute, or when told to. The clock goes and the
    screen is blank again (`D.idle`, the loop's wait while nothing is
    shown).
  - *Asleep*: in `standby()`, after three taps, Sleep, or the idle
    timeout without a phone. The clock goes and Halo goes back to
    standby (`D.sleep`).

  A tap or a press while the clock shows is one as on the blank screen:
  the last module, or the menu; a double or a long press opens the menu.
  A single tap away still brings back the last module, but a
  moment late (`ECHO`, 0.6 s), in case it was the knock of a press.

  What the firmware does (FW `modules/halo/src/lua_button.c`,
  `lua_imu.c`): a press or a tap in standby wakes Halo and is also
  queued to its callback, which runs as soon as Lua does. A single press
  is known only once no second one can follow, and the press knocks the
  arm, so a tap can wake Halo first (`frame.wakeup_source()` is then
  `'imu'`, not `'button'`) and the press come a few hundred ms later.
  So, woken by the button or the IMU, `D.sleep` waits up to `SETTLE`
  (0.8 s) for a press before it decides; input within `ECHO` of the clock
  is the press that brought it. `halo_sandbox.py` hands the waking press
  or tap to the callback as the firmware does. The clock and battery
  come from `glaz.lua` (`status_bar`), as the top bar's do.
- **The host's break** is `"interrupted"` on Halo and `"break signal"`
  on Frame, raised once on both (Frame's `luaport.c` sets its hook back
  to the watchdog's before raising it). glaz_boot's part says which (`D.BREAK`), `glaz_break(e)` tells
  it, and every pcall into the app's or a module's code lets it through
  (`try` in `glaz.lua`). Otherwise the phone could not stop the app for an
  upload, and glaz_boot would take the break for a crash and restart it.
- **Modules.** About, Battery, Bluetooth, Firmware, Uptime, Stopwatch,
  Weather, Notifications (Settings), Sleep, Notifications (list), Tilt,
  Brightness, Files, Recorder, Camera, Time series, Factchecker,
  Assistant and Translate run on Halo too (empty or thin Halo parts; see
  [HALO_PORT.md](HALO_PORT.md)). Draw-heavy apps (tuner, reader, scales,
  …) are still Frame-only. Video is Halo's only
  ([apps/video](../apps/video/README.md)): a clip of camera frames, made
  into an MP4 on the phone.
- **Upload.**
  - Text only: Halo's `require()` refuses bytecode.
  - The picture on the glasses while it runs is a line of text and the
    progress (`HaloPicture`): the eye does not fit the round panel.
  - Room: Halo's firmware has no `frame.file.space()`. Upload estimates
    1 KB LittleFS blocks against 128 KB `/lfs` and refuses an oversized
    set (`ensureHaloRoom`) instead of dying mid-write with `-28`. A file
    of at most 64 bytes, a stub, takes no block: littlefs keeps it in its
    directory (`haloInlineMax`, Zephyr's littlefs cache size). A full
    Menu with every Halo module in files does not fit (about 129 KB of
    100 KB usable), so the big apps and those that need the phone stay
    on the phone ([Thin client](#thin-client)): every app on, that is 37
    files and about 77 KB (98 KB before Camera, Time series,
    Notifications and Weather streamed and the minifier took the blanks
    between tokens). Unpin or turn off apps in monkey-glaz > Menu to
    shrink the set.
  - The text is minified (`lua_min.dart`): comments, indentation and the
    blanks between tokens Lua does not need go, every line break stays,
    so an error's line number is the repository's.

## Fonts

Halo's firmware has Dogica 8 px and its bold, scaled by whole steps, and
loads no others (`font_list` in `modules/halo/src/lua_display.c`). Dogica
is as wide as it is high: at 16 px a row of the round screen holds 11 to
14 characters. So the text of Halo's rows comes in three fonts, picked on
the phone (monkey-glaz > More > Settings > Halo's screen > Text font,
`glaz.font`):

| Font | What it is | A row holds |
| --- | --- | --- |
| Clean small | Noto Sans 12 px (13 px high), 2 bits a pixel, drawn by the phone | about 35 to 44 characters |
| Clean (default) | Noto Sans 15 px (16 px high), 2 bits a pixel, drawn by the phone | about 29 to 36 characters |
| Clean large | Noto Sans 18 px (18 px high), 2 bits a pixel, drawn by the phone | about 24 to 30 characters |
| Small | Dogica 8 px, as Noa draws its answers | 23 to 28 |
| Large | Dogica 16 px, Halo's only font before | 11 to 14 |

- **Clean** (`clean_s`, `clean`, `clean_l`) is rasterised once, at build time,
  by `scripts/halo_font.py --all` (Pillow; Noto Sans Regular, SIL Open Font
  License 1.1, see NOTICE) into `flutter-glaz/assets/fonts/halo_text_12.bin`,
  `halo_text.bin` and `halo_text_18.bin`: printable ASCII, each glyph a box as
  wide as its advance, with four levels of grey.
  The phone sends the selected size with the Lua that draws it (`glaz/glaz_font.halo.lua`,
  which Upload leaves out, so the font costs Halo's file system nothing)
  when Halo asks, in two pieces of 3 KB or less (`FONT_GET`, `FONT`;
  docs/PROTOCOL.md, "Halo's font"). Halo keeps it in memory, about 5 KB,
  until the app restarts or another Clean size is picked, and draws each glyph with `display.bitmap()`,
  its palette the text's colour at 0, 1/3, 2/3 and all of it; index 0 is
  transparent, so the cursor's bar shows between the letters.
- **Without the phone**, or until the font is in (about 0.2 s after a
  connection), Clean is drawn as Large. When it comes, or the setting
  changes, the screen is drawn again in it, unasked (`D.fresh`).
- **Small** sits in the middle of its row's 16 px, so the rows keep their
  places and the cursor's bar its height.
- The top bar, the clock of a press and the splash stay Dogica: they are
  laid out by the character.
- Lines are measured in px of the font (`D.wrap`, `D.text`, `D.cursor`),
  on the glasses and on the phone alike (`HaloText`).

Costs on Halo: the code that measures text in px, fetches the font, scales
bounds and switches fonts is about 2.5 KB of `glaz_app.halo.lua`, which with
every app switched on leaves Halo's files at 86 KB of 100 (`upload_test.dart`); the
link carries 3 to 5 KB once per start of the app. Frame keeps Dogica's
one font: its `D.settings` and `D.fresh` do nothing.

## Thin client

Halo is a thin client for its big apps: small apps live in its file
system, big ones on the phone, which sends one to Halo's memory when it is
opened.

```mermaid
flowchart LR
  MenuPick[Menu pick] --> OnLfs{"app on /lfs, or a stub?"}
  OnLfs -->|app| RequireFile["require from file"]
  OnLfs -->|stub| Fetch["APP_FETCH name"]
  Fetch --> Phone[Phone]
  Phone --> Chunks["pieces, as MODULE_CALL"]
  Chunks --> LoadMem["held in memory, run"]
  LoadMem --> Close["app stopped: let go, collectgarbage"]
```

- **Which apps.** An app whose files (its Halo part and module,
  minified) come to at most 4 KB stays on Halo (`haloResidentMax` in
  `upload.dart`), unless the user unpins it in monkey-glaz > Menu; a
  bigger one is streamed unless pinned. Today that streams Assistant,
  Factchecker and Translate (8 to 9 KB each). Apps that do nothing
  without the phone are streamed however small (`haloStreamedAlways`):
  Video and Camera send what they film, Time series its photos,
  Notifications lists what the phone keeps, Weather asks the phone's
  Internet (2 to 3 KB each); offline they say "needs phone" where they
  would have said "no phone" themselves. Recorder needs the phone too,
  but stays: the phone's record button starts it in the background
  (`MODULE_CALL`), which a stub's stand-in does not do.
  monkey-glaz > Menu shows each Halo app's size and where it
  lives; a pin takes effect at the next Upload, as switching an app on or
  off does.
- **Upload** writes a one-line stub in place of each streamed app
  (`appStub`), so the menu lists it, and its room check counts only what
  goes up. The files of an app that has become streamed go with the rest
  of the old ones.
- **Opening one.** The stub's stand-in, from
  `glaz/glaz_stream.halo.lua`, asks the phone for the app piece by piece
  (`APP_FETCH`; the pieces come as `MODULE_CALL`s to it, under the 4 KB
  receive buffer, `services/app_stream.dart`) and shows how far it got.
  With the last piece the app's files are held in memory ahead of the
  stub (`glaz_hold`, `glaz_boot.halo.lua`), and the stand-in becomes the
  app. On stop they are let go and the garbage collected; the next open
  fetches again, a second or so for 10 KB. Without the phone it says
  "needs phone".
- **Any app** can be streamed as it is, Video too: it runs from memory
  exactly as from a file. Messages: docs/PROTOCOL.md,
  "Streamed apps".
- **Frame is unchanged.** Nothing of it is in `glaz.lua` or
  `glaz_boot.lua`: Frame's heap is full to the last kilobyte with
  Translate running, so even the hooks did not fit. The phone streams to
  Halo only.

### Later: phone-rendered cards

A streamed app still runs its Lua on Halo. The next step for apps whose
work is on the phone anyway (Assistant, Translate, Factchecker send
audio there and get text back) is for the phone to render them too: it
would send ready cards (lines, an icon, a progress bar) that one small
resident viewer on Halo draws and pages, and the taps go back. Halo then
needs no app code for them at all, and a new app is a phone change only.
Nothing of that exists yet.

## Trying it without a Halo

Brilliant Labs' Halo emulator, [`halo-emulator`](https://pypi.org/project/halo-emulator/)
(in [brilliant_sdk](https://github.com/brilliantlabsAR/brilliant_sdk),
`python/packages/halo_emulator`), runs Lua on a stand-in for Halo's
`frame.*` API. It has a 256x256 screen drawn with the firmware's fonts,
taps and the button to inject, and the Bluetooth sends to read back.

glaz's tests run every app on it, as on our emulator of Frame
(docs/TESTING.md). In the root devenv shell:

```sh
halo                              # pytest tests apps -k halo
SHOTS=/tmp/shots halo             # and keep the screens as PNG
```

`tests/sandbox.py` lays out the files as the phone uploads them to Halo,
and `tests/halo_sandbox.py` makes the emulator run monkey-glaz as Halo's
firmware does today, in virtual time like Frame's.

The emulator (2.3.0) follows firmware 0.8.12. Its `frame.file` is simpler
than the firmware's today (`lua_file.c`, 0.8.22):

- it takes only Python's file modes;
- it has no `read(n)`;
- `read()` keeps the line break;
- `listdir()` gives names only.

`halo_sandbox.py` gives it the firmware's `frame.file` instead. It has no
`frame.camera` either.

## Next steps

1. **Upload on a Halo.**
   - Whether uploadScript's writes fit Halo's REPL ring (1 KB). A full one
     refuses the write.
   - Whether `listdir('/')` lists `/lfs`. Upload clears old files with it,
     and the menu finds its modules with it.
   - Its firmware: the Firmware screen offers each pair of glasses only its
     own (`frame-firmware-*`, `halo-firmware-*` in assets/firmware/), and
     has none for Halo yet. Halo updates over MCUmgr, which the app does not
     do yet.
2. **Measure on a Halo.**
   - The MTU Android gets.
   - Whether `bitmap()` draws Frame's icons as they are.
   - The sign of `frame.imu.direction().roll`.
   - How Android reports a full REPL ring.
   - How long a streamed app takes to arrive, and whether 3 KB pieces
     keep within the receive buffer on the radio as in the emulator.
3. **The app on Halo**, in `glaz.lua` and its parts:
   - The temple button is wired (single/double as taps, long as the
     remote's Menu button).
   - The eye before sleep (`glaz_blink`, Frame's only).
   - Module text is wrapped to the round rows, a notification paged;
     modules that draw for themselves draw through `glaz_screen`.
4. **Modules, one by one.**
   - Camera and Time series are on Halo (`glaz_cam` / `glaz_photo` parts);
     Video, Halo's only, films with `glaz_cam`.
   - Draw-heavy mic apps next (tuner, translate, assistant, factcheck).
   - Then Halo's own: firmware updates over SMP.
5. **Sound.** The Assistant's answers go as 8 kHz PCM on Halo's speaker
   (AUDIO RX), over LE Audio only when asked for. LC3 at 16 kHz, as Noa
   sends, would sound better for a quarter of the radio; it needs an LC3
   encoder on the phone (liblc3).
