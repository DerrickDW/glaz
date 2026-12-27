# AGENTS.md

Guide for coding agents working in this repo.

## What this is

monkey-glaz: an on-glasses app and tooling for the Brilliant Labs Halo
smart glasses first, and Frame still. The glasses run Lua; the phone app
(`flutter-glaz/`) or a laptop (Python) talks to them over Bluetooth.

It is a fork of [glaz](https://github.com/antono/glaz) (BSD-3-Clause:
[LICENSE](LICENSE), credits in [NOTICE](NOTICE)). The license forbids
using glaz's author's name to promote the fork: say "based on glaz", no
more. The code keeps glaz's internal names, and they stay: `glaz/`,
`glaz.lua`, `glaz_boot.lua`, `D.*`, the Dart package `glaz`, the
MethodChannels (`glaz/keys`, ...), the glaz service of the Flipper,
`flutter-glaz/`, `flipper-glaz/`. So does the extended Frame firmware's
name (`glaz/stable`, `-glaz` versions, "the glaz firmware"), which is
upstream's. Everything a user sees says `monkey-glaz`: the splash,
Info > About (by Derrick Welch), the phone app's
title, labels, notifications and hints, the shared `Pictures/monkey-glaz`
and `Recordings/monkey-glaz` folders, the app id `dev.monkeyglaz.app`
on Android, Linux, iOS and macOS (so it installs next to upstream glaz,
not over it), the Linux binary and desktop entry, the release assets,
and the Flipper app (its Bluetooth name is `MGlaz`: an advertisement
has no room for more). The glasses' menu root crumb is `Menu`: a
longer name would turn into `..` one level down, on Frame and on Halo.

## Docs

- [`docs/FRAME.md`](docs/FRAME.md) — connecting to the glasses, Lua API
  cheat sheet, known gotchas, repo layout. Start here.
- [`docs/PLATFORM.md`](docs/PLATFORM.md) — development model, hardware,
  firmware, what can be bricked.
- [`docs/PROTOCOL.md`](docs/PROTOCOL.md) — the menu app's wire protocol,
  states, input and design notes.
- [`docs/RECOVERY.md`](docs/RECOVERY.md) — glasses that look dead: out of
  range, stuck apps, and stuck in `Frame Update` after a broken firmware
  update (`scripts/dfu.py` installs a firmware from a computer).
- [`docs/BATTERY.md`](docs/BATTERY.md) — battery drain measurements and
  where the power goes.
- [`docs/AI.md`](docs/AI.md) — the Assistant's AI agent: the providers
  (self-hosted, OpenAI, OpenRouter, Gemini, Anthropic, custom), plain HTTP
  on the LAN; Hermes Agent's API server, and Tailscale serve, tailnet HTTP
  or funnel.
- [`docs/REMOTE.md`](docs/REMOTE.md) — a Bluetooth keyboard, a JX-05 ring or Flipper
  Zero as a remote for the glasses, through the phone; the Flipper's
  monkey-glaz app, paired in monkey-glaz, which Android wakes when the
  Flipper comes near.
- [`docs/SCALES.md`](docs/SCALES.md) — Scales, guitar scales on the
  fretboard: two at once, the boxes, the colours, the input.
- [`docs/FLIPPER.md`](docs/FLIPPER.md) — a Flipper Zero's screen on the
  glasses: the Flipper's RPC over Bluetooth, and how the phone passes it on.
- [`docs/HALO.md`](docs/HALO.md) — Brilliant Labs Halo: hardware,
  Bluetooth, its Lua next to Frame's, firmware and recovery; told apart by
  its name (`lib/frame/model.dart`); what of monkey-glaz runs on it.
- [`docs/TESTING.md`](docs/TESTING.md) — the emulators of Frame and Halo,
  the tests of every app on them, screenshots for the docs, CI.
- [`docs/DEVICES.md`](docs/DEVICES.md) — more than one kind of glasses:
  `name.lua` and its parts `name.frame.lua`, `name.halo.lua`; what goes to
  which glasses, and what the phone lists.

## Layout

- `glaz/` — the app that runs on the glasses: `glaz.lua` (`glaz_app.lua`
  there) and its parts `glaz.frame.lua`, `glaz.halo.lua`, the screen
  (docs/DEVICES.md); parts of `glaz.lua` in files of their own (services,
  file browsing, photo); and `glaz_boot.lua`, which loads the app and
  restarts it; its part for the glasses (`glaz_boot.frame.lua`) is
  `main.lua` there. See docs/FRAME.md
- `apps/` — one directory per menu item, `apps/<name>/`: `<name>.lua`,
  its part for each pair of glasses it runs on (`reader.frame.lua`), and a
  `README.md` with screenshots (`screens/`) and how the app works
- `scripts/` — every script, run individually: `check.sh` (static
  checks, no device needed), `host_test.py` (reference host: uploads
  everything, then listens), diagnostics
- `tests/` — every app tested on emulated glasses: Frame in our emulator
  (`tests/frame_emulator/`), Halo in Brilliant Labs' (`tests` in the root
  shell; docs/TESTING.md)
- `sprites/` — the eye as glasses pixel art, for `scripts/show_sprite.py`;
  not uploaded: the phone draws the eye itself during Upload
- `flutter-glaz/` — the Flutter companion app (phone side)
- `flipper-glaz/` — a Flipper Zero remote for the glasses, in Rust, with
  its own `devenv.nix` (a draft; see its README)
- `devenv.nix` — the development environment (Lua, Python, firmware)
- `flutter-glaz/devenv.nix` — the companion app's own: Flutter, Android SDK
- `flake.nix` — the companion app as a Linux desktop package (`nix run`)

## Setup

Everything comes from [devenv](https://devenv.sh), in two separate shells.
The root one (`devenv.nix`, `devenv.yaml`) has Lua 5.4, the Python host
tools and the firmware toolchain; `flutter-glaz/` has its own with Flutter
and an Android SDK. Linux first, macOS works too.

```sh
devenv shell             # in the repository root
check                    # scripts/check.sh
upload                   # python scripts/host_test.py
python scripts/connect.py
python scripts/phone_lua.py 'frame.battery_level()'   # through the phone
tests                    # every app on emulated Frame and Halo (pytest)
screens -o docs/screens  # screenshots of every app, for the docs

cd flutter-glaz && devenv shell   # first run downloads the Android SDK
emulator-start &         # Android emulator
apk                      # the phone app, Lua bytecode and firmware first
```

To try Lua on the glasses while the phone holds them, use
`scripts/phone_lua.py` (the phone app's Lua console, open to a computer);
see docs/FRAME.md, "Quick connect".

### Building the phone app

Build Flutter only in the app's own shell, `flutter-glaz/devenv.nix`; the
root shell has no Flutter. From a script or an agent, without entering
the shell:

```sh
cd flutter-glaz
devenv shell -- apk          # debug APK
devenv shell -- linux-app    # the Linux desktop app
```

`apk` does, in order: `reveal-key` (the signing key), `tool/compile_lua.sh`
(the Lua bytecode, from the firmware's Lua in `../../lab-frame-codebase`
or `$FRAME_CODEBASE`), `tool/fetch_firmware.sh` (the three newest
official releases via `gh`, plus our build of firmware branch
`glaz/stable`, which must be there: `firmware` in the root shell builds
it; `FIRMWARE_FEATURE=glaz/<topic>` adds a feature branch's build, after
`firmware glaz/<topic>`), then `flutter build apk --debug`. The result is
`flutter-glaz/build/app/outputs/flutter-apk/app-debug.apk` (about 170 MB).
Gradle alone takes about 4 minutes, so give the command a 10-minute
timeout. Check that the build used the fork's key and not the debug key:
`apksigner verify --print-certs` (from `$ANDROID_HOME/build-tools/*/`,
inside the shell) shows `CN=Derrick Welch`, not upstream's
`CN=glaz, O=glaz`.

**The signing key.** The phone app is signed with one key everywhere, so
any build installs over any other: the fork's own keystore,
`flutter-glaz/android/glaz.jks` (alias `upload`, `CN=Derrick Welch`), and
its `key.properties`, kept encrypted by
[git-secret](https://sobolevn.me/git-secret/) as `*.secret`. They are
encrypted to Derrick's GPG key only (`git secret whoknows`), so only he
can decrypt them; upstream glaz's key is gone. The app's devenv decrypts
them (`reveal-key`) on entering the shell and before `apk`, when they are
missing or older than their `.secret`, for those whose GPG key was added
(`git secret tell`). Anywhere else `reveal-key` says "no GPG key for it
here; builds use the debug key": such a build is signed with the
machine's own debug key and will not install over a release. After
changing the key: `git secret hide`, and update the CI secrets
`ANDROID_KEYSTORE` (base64 of the keystore) and `ANDROID_KEY_PROPERTIES`
(.github/workflows/release.yml).

Without devenv, the host tools alone still work from a plain venv:

```sh
python3 -m venv .venv
.venv/bin/pip install -r requirements.txt
.venv/bin/python scripts/connect.py
```

## Rules

- Frame-side Lua must be **ASCII only** — non-ASCII bytes break upload.
- Frame runs **Lua 5.4**; check with 5.4, not older versions.
- Run `scripts/check.sh` after changing any `.lua` file, and the tests
  (`pytest tests apps`, docs/TESTING.md): CI runs both.
- A new menu item gets its tests too: `apps/<name>/test_<name>.py`, on every
  pair of glasses it goes to.
- Adding a menu item: add a directory `apps/<name>/` with `name.lua`, its
  part for each pair of glasses it runs on (`name.frame.lua`, empty
  `return {}` if it has nothing of its own), and a `README.md`: what the
  app is for, its screenshots (`scripts/screenshots.py --readme name`
  makes `screens/<glasses>.png`) and how it works. List it in the `MENU`
  tree in `glaz/glaz.lua`, as an asset folder in
  `flutter-glaz/pubspec.yaml`, and link its Lua into the phone's assets
  with `flutter-glaz/tool/link_apps.sh` (a test checks both). See `docs/PROTOCOL.md` and
  `docs/DEVICES.md`. A change to how an app works updates its README.
- **Glasses memory is small**: about 135 KB of Lua heap, 89 KB of it the
  app's from the start. Apps hold only what their screen shows; the
  phone keeps the data and sends small windows (a few hundred bytes) as
  the glasses ask for them; streamed sound or pictures are let go of
  packet by packet (`collectgarbage('step')`); no table grows with time.
  See docs/PROTOCOL.md, "Memory on the glasses".
- What differs between Frame and Halo goes in the parts, never in a check
  of which glasses these are (docs/DEVICES.md); `check.sh` holds to it.
- Every commit that changes an app bumps its version in the same commit,
  by [SemVer](https://semver.org): major for a breaking change (the other
  side or saved data no longer works with it), minor for a feature, patch
  for a fix. Docs, tests and tooling alone bump nothing. While a version
  is `0.x`, a breaking change bumps the minor.
  - Glasses (`glaz/`, `apps/`, `sprites/`): `VERSION` in
    `apps/about/about.lua`, shown in Info > About.
  - Phone (`flutter-glaz/`): `version` in `flutter-glaz/pubspec.yaml` and
    `appVersion` in `lib/screens/about_screen.dart` (a test keeps them
    equal); the `+N` build number goes up by one with every bump.
  - Flipper (`flipper-glaz/`): `version` in `flipper-glaz/Cargo.toml`;
    `app_version` in its manifest (`src/main.rs`) goes up by one with
    every bump.
  - A commit that changes both bumps both.
