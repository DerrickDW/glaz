# Halo app port (branch `halo-apps`)

What changed so more of monkey-glaz runs on Brilliant Labs Halo, while **Frame
keeps working the same way**. Physical Frame was not available for this
branch; Frame is covered by the existing emulator tests (`pytest` /
`frame` fixture) and by keeping every Frame path in `*.frame.lua`.

Builds on the GATT 512 clamp in `halo-512-fix` / [PR #15](https://github.com/antono/glaz/pull/15).

## How Frame stays operational

| Rule | Why Frame is unchanged |
| --- | --- |
| Shared `name.lua` + `name.frame.lua` / `name.halo.lua` | Phone uploads only the connected model's parts ([DEVICES.md](DEVICES.md)). Frame never receives Halo parts. |
| No `HARDWARE_VERSION` / `display.width()` in shared Lua | `check.sh` refuses them; differences live in parts. |
| Empty or rich Frame parts kept | Apps that already ran on Frame still have `*.frame.lua`; logic that moved into `D.*` is implemented again for Frame with the old APIs. |
| Emulator tests | Behavioral tests that need Frame-only hardware (eye blink, panel brightness register, etc.) stay on the `frame` fixture. Dual-device tests use `glasses`, which parametrizes over every model that has a part. |

If a Frame regression appears, prefer fixing the Frame part or the shared
call into `D`, not adding a runtime "if Halo" branch.

## This wave (glasses 0.47.0, phone 4.19.0)

### New or filled Halo parts

| App | Halo part | Why it works on Halo | Frame |
| --- | --- | --- | --- |
| Sleep | short-line `sleep.halo.lua` | Sleep asks monkey-glaz to deep-sleep; shell `D.sleep()` is already `standby()` on Halo / `sleep()` on Frame. | Same shared Lua; Frame part empty as before. |
| Notifications | empty `notifications.halo.lua` | List/open uses Bluetooth + phone protocol only; five rows match Halo's layout. | Unchanged. |
| Tilt | empty `tilt.halo.lua` | `frame.imu.direction()` exists on both; UI is plain status text. | Unchanged. |
| Brightness | `brightness.halo.lua` | Shared picker calls `D.set_brightness` / `D.get_level`; Halo maps `-2..2` to `10/25/50/75/100%` and calls `frame.display.brightness(pct)` (Halo's `set_brightness` saves to NVS without applying live to the panel), reading the persisted level via `frame.display.brightness()`. | Same contract in `brightness.frame.lua` (`set_brightness(-2..2)`). |
| Files | `files.halo.lua` | Shared browser calls `D.listdir` / `D.open`; Halo lists `'.'` under `/lfs`, Frame lists `'/'`. | Frame part opens `'/'` as before. |
| Recorder | `recorder.halo.lua` | `D.start_mic` uses `encoder='pcm'` + bit_depth; same `0x1F`/`0x05`/`0x06` to the phone. Drain before `stop()` so Halo does not clear unread samples. | `recorder.frame.lua` keeps Frame `start{sample_rate, bit_depth}`. |
| Camera | `photo.halo.lua` + `glaz_cam.halo.lua` + `glaz_photo.halo.lua` | Shared photo uses `D.wake` / `D.capture_and_send`; Halo captures JPEG at 640 via `frame.camera`, same `0x1A` / `0x07` / `0x08` wire, after setting Noa's mpix pipeline (optional 3x3 denoise, Camera's `denoise`). No aim cross on the round panel. | `photo.frame.lua` keeps `camera.min` + aim cross. |
| Time series | `timeseries.halo.lua` | Same `D.*` capture contract as Camera; interval UI is plain status text. | `timeseries.frame.lua` keeps `camera.min` + AE. |
| Factchecker | `factcheck.halo.lua` | Shared module uses `D.start_mic` / `D.text` / layout from the part; Halo PCM mic + centred rows. | `factcheck.frame.lua` keeps Frame mic + `display.text` layout. |
| Assistant | `assistant.halo.lua` | Same `D.*` mic + text contract as Factchecker; chats and log on the round panel. | `assistant.frame.lua` keeps Frame layout (5 chat rows / 4 log rows). |
| Translate | `translate.halo.lua` | Voice uses `D.start_mic`; Photo uses `glaz_photo` / `D.sleep_camera`; chooser and log via `D.text`. | `translate.frame.lua` keeps Frame mic, camera power and layout. |

### Phone

- **`media_access.dart`:** `setState` uses a block body so the callback does not *return* a `Future` (fixes the Flutter error seen on Halo hardware in PR #15).
- **Remote:** Photo and Record controls show only when the connected model has `photo` / `recorder` parts (both present on Halo now). Halo also gets a **Speaker beep** button (`HaloSpeaker`: LUA_EVAL `glaz_speaker` + GATT AUDIO RX, or a Lua preset if AUDIO RX is missing).
- **Speaker:** `glaz_speaker.halo.lua` + `Link.writeHaloAudio` (GATT `7a230005`). Assistant answers go over LE Audio when Android routes speech to Halo (phone 4.30.0), and on this speaker when it would not: Android TTS to a WAV file, 8 kHz PCM, paced by `HaloSpeaker.play` (phone 4.28.0; [PROTOCOL.md](PROTOCOL.md), "Assistant").
- **Button:** Halo temple button is single/double → 1/2 taps (same as the arm), and long → the remote's Menu button, show or hide the menu (glasses 0.55.1; before, 3 taps: sleep); re-wired after standby with the tap callback. On a dark screen, a single press shows the clock instead (glasses 0.48.0; [HALO.md](HALO.md), "The clock of a press").

### Weather (already on Halo)

Weather already had an empty Halo part. A "permission" failure on hardware is almost always phone-side: enable **Network** and allow **Weather** under monkey-glaz > Menu (host returns HTTP 403 `not allowed: monkey-glaz > Menu` otherwise). Not a glasses API gap.

## Still Frame-only (next waves)

Tuner (needs bitmaps + mic), custom-draw apps (reader, scales, flipper, term, …), MCUmgr firmware. Plan: port via the parts pattern; APIs from [Brilliant Halo Lua docs](https://docs.brilliant.xyz/halo/halo-sdk-lua/) and [halo-firmware PROTOCOL.md](https://github.com/brilliantlabsAR/halo-firmware/blob/main/applications/halo/PROTOCOL.md).

## Emulator notes (why some tests stay on Frame)

- Halo’s round panel **clips** lines (`D.fit`); Frame’s exact-string layout tests for Notifications and Files use the `frame` fixture, with a Halo **smoke** open test each.
- Halo emulator `set_imu_direction` does not set **heading** (always `h0`); heading extremes stay Frame-tested.
- Halo emulator has no `.asleep` flag; tests use `Glasses.asleep` (Frame flag, or blank panel on Halo).
- Camera size / aim-cross tests stay on Frame; Halo has open/shoot smokes. Opening Camera while a Time series is in the background needs `@pytest.mark.heap(8)` on the emulator (source + two `camera.min` loads); Frame bytecode fits.

## How to verify

```sh
# repo root devenv (or a venv with requirements.txt)
check
pytest apps/sleep apps/notifications apps/brightness apps/files apps/tilt \
  apps/recorder apps/photo apps/timeseries -q
pytest apps/sleep apps/notifications apps/brightness apps/files apps/tilt \
  apps/recorder apps/photo apps/timeseries -k halo -q
```

On physical Halo (slim Upload ~92 KB, then Camera + Time series, 2026-12-11):
Sleep/wake, Notifications, Tilt, Brightness menu, Files, Recorder (+ phone
transcribe), Weather, Translate (voice), Camera (glasses + Remote), Time
series, temple button (1/2/3 taps), and Remote speaker beep all worked.
Some app text is cut off on the round panel (layout / `D.fit` — FW
viewport vs converting draw/rows later). Reader does **not** — no
`reader.halo.lua` yet (custom draw; phone `APP_OPEN reader` is a no-op
without the module on `/lfs`). Translate photo works on the wire (OCR + translate), but Halo
`D.text` hard-cuts each log line to ~12–14 chars while the phone still
wraps at Frame’s 530 px — so a long result shows as e.g. `danger pinch
point c`. Fix later: wrap for Halo’s width (or more Halo rows). Untested
on device: Assistant, Factchecker (need an Agent URL — OpenAI-compatible /
Hermes on the tailnet; not the Gemini key). Frame: same Upload path with
a Frame connected (or rely on CI / local Frame emulator) — this branch
was not run on physical Frame.

### LittleFS full (`error writing to file: -28`)

Halo’s `/lfs` is **128 KB**. A full Menu (Assistant + Factchecker +
Translate + Camera + …) as Lua **source** does not fit. Symptoms: Upload
fails with `-28`, then `no app on the glasses`, display hung / won’t
reboot into the app.

1. **Clear `/lfs`:** hold the temple button while plugging the charger
   for **10+ seconds** until the LED blinks once a second (factory
   reset; bonds go too — forget Halo in phone Bluetooth, re-pair).
2. **Restart only** (no erase): same hold, but release within 10 s.
3. Rebuild the phone app (Upload dialog shows Halo KB preflight and
   blocks Upload when over budget), then in **monkey-glaz > Menu** switch off
   large apps first (Assistant, Factchecker, Translate at least), Upload
   a slim set, then turn modules back on a few at a time and Upload again.
