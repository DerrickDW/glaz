# Privacy Policy — monkey-glaz

*Last updated: 2026-12-28*

## Zero Data Collection

**monkey-glaz collects no personal data.**

- No analytics or telemetry
- No crash reporting SDKs
- No advertising or tracking SDKs
- No user accounts or sign-in
- No servers operated by the developer

You can inspect the complete source code at
[github.com/DerrickDW/monkey-glaz](https://github.com/DerrickDW/monkey-glaz).

## Data Stored Locally on Your Device

Everything monkey-glaz creates stays on your phone and your glasses:

- **Photos, videos, and voice recordings** captured from your glasses are
  saved directly to your phone (`Pictures/monkey-glaz`, `Movies/monkey-glaz`,
  and `Recordings/monkey-glaz`).
- **Assistant chats, notification history, and app settings** are stored
  locally in the app's private storage on your phone.
- **API keys and custom headers** you enter for an AI provider are stored
  locally on your phone using Android encrypted storage (`flutter_secure_storage`)
  and are never sent anywhere except to the provider endpoint you configured.
- **Voice transcription and translation** run on-device using Google ML Kit
  offline language models when you use Recorder, Translate, Assistant, or
  Factchecker.

## Optional Network Connections You Control

monkey-glaz makes network requests **only** when you enable and use a feature
that connects to a service you choose:

- **AI Agent (Assistant & Factchecker):** When you ask a question, your
  prompt (and a glasses photo if you allow photo access and ask what you see)
  is sent directly from your phone to the AI server you configured (your own
  self-hosted server such as Hermes, Ollama, or LM Studio, or a provider you
  chose such as OpenAI, OpenRouter, Google Gemini, Anthropic, DeepSeek, or a
  custom URL). That provider's own privacy policy applies to requests you
  send them.
- **Weather:** When enabled and opened on the glasses, requests weather data
  from `wttr.in` for the city you entered (or your approximate coordinates if
  you grant Location permission).
- **Gemini browser (Frame):** Connects only to Gemini capsule servers you open.
- **Terminal (Frame):** Connects only to SSH servers you configure.
- **Optional tips (Google Play):** If you choose to leave a voluntary tip in
  **More > About > Support monkey-glaz**, the transaction is processed
  entirely by Google Play Billing. monkey-glaz receives no payment details
  and stores no personal information.

## Permissions Used

Each Android permission is used solely for its corresponding glasses feature:

- **Bluetooth (`BLUETOOTH_SCAN`, `BLUETOOTH_CONNECT`, foreground connected
  device service):** Connects to your Brilliant Labs Halo or Frame smart
  glasses (and optional Flipper Zero remote) and keeps the link alive.
- **Notifications (`POST_NOTIFICATIONS`, Notification Listener):** Optional;
  shows the connection status notification and forwards phone notifications
  to your glasses when enabled.
- **Microphone (`RECORD_AUDIO`):** Required by Android's on-device speech
  recognizer (ML Kit) for transcribing audio streamed from the glasses, and
  for the Frame Tuner phone-mic option.
- **Location (`ACCESS_FINE_LOCATION` / `ACCESS_COARSE_LOCATION`):** Optional;
  used only if you allow the Weather app to look up local weather (and on
  Android 11 and older for Bluetooth scanning).
- **Accessibility (`KeyRemoteService`, direct GitHub APK only):** Not included
  in the Google Play build. In the direct GitHub APK, this is optional and
  off by default; it lets a Bluetooth ring or keyboard drive the glasses
  while the app is in the background if you explicitly enable it in Android
  Accessibility settings.

No broad photo, video, or audio read permissions (`READ_MEDIA_*` /
`READ_EXTERNAL_STORAGE`) are requested: Android 11+ scoped storage lets
monkey-glaz save and view the photos, videos, and recordings it creates
without accessing any other media on your phone.

## Contact

Questions or privacy concerns can be raised on GitHub Issues:
[github.com/DerrickDW/monkey-glaz/issues](https://github.com/DerrickDW/monkey-glaz/issues).
