<p align="center">
  <img src="flutter-glaz/assets/logo/logo.png" width="128" alt="monkey-glaz: a pixel-art eye">
</p>

# monkey-glaz

**[Download the latest Android APK](https://github.com/DerrickDW/monkey-glaz/releases/latest)** · **[Privacy Policy (Zero Data Collected)](PRIVACY.md)**

An open-source, Halo-first on-glasses app suite and companion phone app for
[Brilliant Labs Halo](https://brilliant.xyz/products/halo) smart glasses
(with [Brilliant Labs Frame](https://brilliant.xyz/products/frame) still
supported).

monkey-glaz is based on [glaz](https://github.com/antono/glaz); see
[NOTICE](NOTICE) for full attributions to glaz, Brilliant Labs' Noa, and Noto
Sans. It is an independent community project and is not made or endorsed by
the authors of glaz or by Brilliant Labs.

The Android app uses package id `dev.monkeyglaz.app` so it installs alongside
upstream glaz without overwriting it.

<p align="center">
  <img src="apps/weather/screens/halo.png" height="256"
       alt="Weather on Halo's round screen (emulator)">
  <img src="apps/stopwatch/screens/halo-running.png" height="256"
       alt="Stopwatch running on Halo (emulator)">
  <img src="apps/notifyset/screens/halo-notification.png" height="256"
       alt="A phone notification on Halo (emulator)">
</p>

## What works on Halo

Tested in Brilliant Labs' Halo emulator and on physical Halo hardware
(see [docs/HALO.md](docs/HALO.md) and [docs/HALO_PORT.md](docs/HALO_PORT.md)):

### Display, Fonts & Live HUD Calibration
- **Round-screen layout:** Every line wraps to the circle's chord at its row
  height, with per-model text wrapping on the phone and multi-page
  notifications.
- **Clean Noto Sans fonts:** Choose **Clean small (12 px)**, **Clean (15 px,
  default)**, or **Clean large (18 px)** anti-aliased Noto Sans fonts sent
  from the phone (0 bytes of Halo flash), alongside Halo's built-in Dogica
  **Small (8 px)** and **Large (16 px)**.
- **Live HUD Calibration & Scale:** Adjust display pan offset (`-50..50` X/Y)
  and usable HUD bounds scale (**75%–100%**) live on Halo from **More >
  Settings > Display > Calibrate** (rendered over `LUA_EVAL`, 0 bytes of Halo
  flash).
- **Halo colour:** Pick an accent colour for the cursor highlight bar,
  breadcrumbs, and optional outer edge ring; battery text colours
  green/yellow/red by level.
- **Quick-glance clock:** While Halo is asleep or away, a single press of the
  temple button shows the time (12h or 24h) plus glasses and phone battery
  for 5 seconds, then returns to sleep.

### Hybrid Thin Client (Every App Fits)
Halo's `/lfs` flash is 128 KB (~100 KB usable). Small standalone apps stay
resident on Halo while larger and phone-dependent apps (Assistant,
Factchecker, Translate, Video, Camera, Time series, Notifications, Weather)
stay on the phone and stream into Halo's RAM on demand — so **every Halo app
fits at once with ~14 KB free**. You can pin or unpin individual apps in the
phone's **Menu** tab.

### Apps on Halo
- **Assistant:** Ask aloud, hear answers on **Halo's bone-conduction speaker**
  (AUDIO RX with LE Audio coexistence) or headphones, and read along on the
  lens. Works with **any AI provider** ([docs/AI.md](docs/AI.md)):
  - Self-hosted (Hermes Agent, Ollama, LM Studio, on-phone AI Edge Gallery)
  - OpenAI, OpenRouter, Google Gemini, Anthropic, DeepSeek, or any custom
    OpenAI-compatible endpoint
  - Per-provider API keys, custom HTTP headers, extra JSON body, editable
    system prompt, live camera vision (`@photo`), and optional glasses control
    (`@open`, `@set`, `@notify`, `@press`).
- **Factchecker:** Listens in the background; tap to check claims with your
  AI agent (true green, false red, partly yellow).
- **Translate:** Live voice translation and upright photo OCR translation,
  offline once ML Kit language packs download.
- **Camera & Time series:** Upright 640×480 photos using Noa's `libmpix`
  colour pipeline (`debayer_2x2`, black level, white balance) plus optional
  3×3 median denoise, saved to `Pictures/monkey-glaz`.
- **Video (Halo-only):** Pipelined JPEG-to-MP4 recording (`192×144` potato,
  `320×240`, `480×352`, or `640×480`; `VERY_LOW` to `VERY_HIGH` quality; `Max`
  pipelined capture with 7.5 ms BLE interval or paced 2/1/0.5 fps), exported
  upright to `Movies/monkey-glaz`.
- **Notifications:** Phone notifications forwarded to the glasses and
  browsable newest-first.
- **Recorder:** Voice recorder with on-device transcription, saved to
  `Recordings/monkey-glaz`.
- **Stopwatch, Weather, Files, Battery, Tilt, Brightness, Notification
  settings, Sleep, Bluetooth, Uptime, Firmware, About.**

### Controls

| Gesture | Action |
| --- | --- |
| Tilt head toward a shoulder and back | Scroll menu / pages up or down |
| Single tap (or Halo single button press) | Select, or reopen last app (button press while asleep/away shows the glance clock) |
| Double tap (or Halo double press) | Go back one level; wake from sleep |
| Triple tap | Sleep from anywhere |
| Halo long press | Toggle the menu from anywhere (never sleeps) |

### On Frame
All core apps above (except Halo-only Video), plus **Gemini** (small web),
**Reader** (speed reading), **Tuner**, **Scales**, **Flipper** (Flipper Zero
screen), **Terminal** (SSH), and **Tap tune**. Some features use the extended
Frame firmware ([docs/FIRMWARE.md](docs/FIRMWARE.md)).

### On the Phone
`flutter-glaz` runs on Android and Linux desktop:
- Seamless BLE reconnection (including attaching directly when Android's OS
  reconnects Halo over LE Audio after sleep)
- App uploader, Lua console, live remote, keyboard/ring/Flipper Zero remote
  support, photo/video/recording galleries, and diagnostic log

## Privacy & Open Source

- **Free & zero data collection:** No analytics, no telemetry, no crash
  reporters, no ads, no accounts, no developer servers. See
  [PRIVACY.md](PRIVACY.md).
- **Inspect the code:** Everything is open source under the
  [BSD 3-Clause License](LICENSE) (see [NOTICE](NOTICE) for third-party
  attributions).

## Building & CI

GitHub Actions automatically:
- Runs static Lua checks and the full ~2,100-test emulated Frame & Halo suite
  (`.github/workflows/tests.yml`)
- Builds a signed Android APK artifact on pushes to `halo-apps` / `main`
  (`.github/workflows/android-build.yml`)
- Publishes GitHub Releases with signed direct `.apk` (includes optional
  background Bluetooth keyboard & JX-05 ring remote), Google Play `play`
  `.aab` (no `AccessibilityService` or broad media permissions), Linux
  desktop bundle, and Frame firmware zips (`.github/workflows/release.yml`)

To build locally with [devenv](https://devenv.sh):

```sh
git clone https://github.com/DerrickDW/monkey-glaz.git
cd monkey-glaz
devenv shell        # Lua 5.4 and Python tools
check               # static checks; no glasses needed
tests               # every app on emulated Frame and Halo
```

Phone & desktop app:

```sh
cd flutter-glaz
devenv shell        # Flutter + Android SDK
apk                 # signed debug APK (build/app/outputs/flutter-apk/)
linux-app           # Linux desktop app
```

The fork's release/upload signing key is encrypted via `git-secret` to
Derrick's GPG key (and stored in GitHub Actions secrets); other contributors'
local builds automatically fall back to their machine's debug key (see
[AGENTS.md](AGENTS.md)).

The Linux desktop app is also available as a Nix flake:
`nix run github:DerrickDW/monkey-glaz`.

## Documentation

- [docs/HALO.md](docs/HALO.md) — Halo hardware, Bluetooth, LE Audio, fonts,
  thin client, and Lua differences
- [docs/HALO_PORT.md](docs/HALO_PORT.md) — Halo port status, app by app
- [docs/AI.md](docs/AI.md) — AI providers, self-hosted Hermes/Ollama/LM
  Studio, headers, extra body, and system prompt
- [docs/DEVICES.md](docs/DEVICES.md) — Frame vs Halo parts
- [docs/PROTOCOL.md](docs/PROTOCOL.md) — wire protocol, states, memory
- [docs/TESTING.md](docs/TESTING.md) — Frame & Halo emulators and tests
- [docs/FRAME.md](docs/FRAME.md), [docs/PLATFORM.md](docs/PLATFORM.md),
  [docs/FIRMWARE.md](docs/FIRMWARE.md), [docs/RECOVERY.md](docs/RECOVERY.md),
  [docs/BATTERY.md](docs/BATTERY.md)
- [docs/REMOTE.md](docs/REMOTE.md), [docs/FLIPPER.md](docs/FLIPPER.md),
  [docs/SCALES.md](docs/SCALES.md)
- [PRIVACY.md](PRIVACY.md) — privacy policy
- [AGENTS.md](AGENTS.md) — contributor & agent guidelines

## Issues & License

Report bugs or feature requests on
[GitHub Issues](https://github.com/DerrickDW/monkey-glaz/issues).

Licensed under the [BSD 3-Clause License](LICENSE). See [NOTICE](NOTICE) for
glaz, Noa, and Noto Sans credits; `data.min.lua` and `camera.min.lua` in
`flutter-glaz/assets/lua/lib/` come from
[frame-msg](https://github.com/CitizenOneX/frame_msg_python) and keep their
copyright.
