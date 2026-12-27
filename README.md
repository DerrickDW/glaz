<p align="center">
  <img src="flutter-glaz/assets/logo/logo.png" width="128" alt="monkey-glaz: a pixel-art eye">
</p>

# monkey-glaz

**[Download the Android APK from the releases page](https://github.com/DerrickDW/glaz/releases/latest)**

A menu of small apps for
[Brilliant Labs Halo](https://brilliant.xyz/products/halo) smart glasses,
with a companion app for your phone.
[Brilliant Labs Frame](https://brilliant.xyz/products/frame) is still
supported. monkey-glaz is based on
[glaz](https://github.com/antono/glaz); see [NOTICE](NOTICE) for what
it takes from glaz and from Brilliant Labs' Noa, and what was changed. It
is not made or endorsed by the authors of glaz or by Brilliant Labs.

The phone app installs next to glaz, not over it: its Android id is
`dev.monkeyglaz.app`.

<p align="center">
  <img src="apps/weather/screens/halo.png" height="256"
       alt="Weather on Halo's round screen (emulator)">
  <img src="apps/stopwatch/screens/halo-running.png" height="256"
       alt="Stopwatch running on Halo (emulator)">
  <img src="apps/notifyset/screens/halo-notification.png" height="256"
       alt="A phone notification on Halo (emulator)">
</p>

## What it does

On the glasses, a menu of apps that you drive by tapping and tilting your
head. On the phone, the companion app keeps your photos and recordings,
sends your notifications to the glasses, and lets the apps on them use
the internet.

| Gesture | What it does |
| --- | --- |
| Tilt your head to a shoulder and back | Scroll the menu up or down |
| One tap | Select, or bring back the last app you used |
| Two taps | Go back, also one level up inside an app; wake the glasses up from sleep |
| Three taps | Go to sleep, from anywhere |

On Halo, the temple button works too: a press, a double press and a long
press (see [docs/HALO.md](docs/HALO.md)).

### On Halo

These run on Halo (tried in Brilliant Labs' Halo emulator, and on
physical Halo as listed in [docs/HALO_PORT.md](docs/HALO_PORT.md)):

- **Apps:** Assistant, Factchecker, Translate, Notifications, Camera,
  Time series, Recorder, Stopwatch, Files, Weather
- **Sensors:** Battery, Tilt
- **Settings:** Brightness, Notifications, Sleep
- **Info:** Bluetooth, Uptime, Firmware, About

Halo's file system holds 128 KB, so a full menu does not fit as source:
switch off the apps you don't need in the phone's Menu tab before
Upload. The phone checks the room first and refuses a set that is too
big. Some text is still cut short on the round screen. See
[docs/HALO.md](docs/HALO.md) for the hardware, its Lua and what differs
from Frame.

### On Frame

Everything above, plus Gemini (the small web), Reader (speed reading),
Tuner, Scales, Flipper (a Flipper Zero's screen), Terminal (SSH) and Tap
tune. Some features need the extended Frame firmware; see
[docs/FIRMWARE.md](docs/FIRMWARE.md).

### The apps

- **Assistant**: ask a question out loud and read the answer on the
  glasses. The AI agent behind it is a server of your own (Hermes Agent,
  Ollama, LM Studio), OpenAI, OpenRouter, Google Gemini, Anthropic, or
  any server that speaks the OpenAI chat API ([docs/AI.md](docs/AI.md)).
  Chats are kept on the phone.
- **Factchecker**: listens to a conversation; tap when you hear a claim,
  and an AI agent checks it. True in green, false in red, partly true in
  yellow.
- **Translate**: what the other person says, translated as it is said,
  offline once the languages are downloaded; or the text on a photo.
- **Notifications**: your phone's notifications, newest first.
- **Camera** and **Time series**: a photo, or one every 1 to 60 seconds;
  they are saved on the phone.
- **Recorder**: a voice recorder; the phone writes a transcript.
- **Stopwatch**, **Files** (the files on the glasses), **Weather** (from
  wttr.in).
- Each app has its own README in `apps/<name>/`, with screenshots.

### On the phone

The companion app, `flutter-glaz`, runs on Android and on the Linux
desktop. It connects to the glasses and tells Halo from Frame, uploads
the menu and the apps you pick, keeps photos and recordings, holds each
app's settings, and has a remote, a Lua console and a log. See
[flutter-glaz/README.md](flutter-glaz/README.md).

## Building

You need [devenv](https://devenv.sh), which installs everything else.
There are two shells: the repository root has Lua 5.4 and the Python
tools, and `flutter-glaz/` has its own with Flutter and the Android SDK.

```sh
git clone https://github.com/DerrickDW/glaz.git monkey-glaz
cd monkey-glaz
devenv shell        # Lua and Python
check               # static checks; no glasses needed
tests               # every app on emulated Frame and Halo
```

The phone app, from its own shell:

```sh
cd flutter-glaz
devenv shell        # the first run downloads the Android SDK; this takes a while
apk                 # build the phone app (build/app/outputs/flutter-apk/)
linux-app           # or build it as a Linux desktop app
```

The fork's signing key decrypts only for Derrick, so his builds install
over each other; anyone else's build is signed with their machine's debug key
(see [AGENTS.md](AGENTS.md), "Building the phone app").

The Linux desktop app is also a Nix flake:
`nix run github:DerrickDW/glaz`.

## Documentation

- [docs/HALO.md](docs/HALO.md): Brilliant Labs Halo: its hardware,
  Bluetooth and Lua next to Frame's, and what runs on it.
- [docs/HALO_PORT.md](docs/HALO_PORT.md): the Halo port, app by app.
- [docs/DEVICES.md](docs/DEVICES.md): each file's parts for Frame and
  Halo, and what goes to which glasses.
- [docs/FRAME.md](docs/FRAME.md): connecting to Frame, the Lua API, and
  known gotchas.
- [docs/PROTOCOL.md](docs/PROTOCOL.md): how the menu works, and how the
  phone and the glasses talk to each other.
- [docs/TESTING.md](docs/TESTING.md): the emulators of Frame and Halo,
  and the tests.
- [docs/PLATFORM.md](docs/PLATFORM.md), [docs/FIRMWARE.md](docs/FIRMWARE.md),
  [docs/RECOVERY.md](docs/RECOVERY.md), [docs/BATTERY.md](docs/BATTERY.md):
  Frame's hardware and firmware, recovery, and the battery.
- [docs/AI.md](docs/AI.md): the AI agent behind the Assistant and
  Factchecker, provider by provider.
- [docs/REMOTE.md](docs/REMOTE.md), [docs/FLIPPER.md](docs/FLIPPER.md):
  remotes, and the Flipper Zero.
- [AGENTS.md](AGENTS.md): the rules for contributing (also used by coding
  agents).

## Problems

Report bugs in [GitHub issues](https://github.com/DerrickDW/glaz/issues).

## License

[BSD 3-Clause](LICENSE), the license of glaz, which monkey-glaz is based
on; [NOTICE](NOTICE) has the credits. `data.min.lua` and `camera.min.lua`
in `flutter-glaz/assets/lua/lib/` come from
[frame-msg](https://github.com/CitizenOneX/frame_msg_python) and keep its
copyright.
