# Video

Records a rough clip with Halo's camera: every frame is a photo, sent to
the phone as soon as it is taken, and the phone makes an MP4 of them when
the clip ends. Over Bluetooth that comes to about 1 to 3 frames a second,
with no sound: a flip book of a walk or a task more than a film. It goes
on recording when you leave it.

## Screenshots

Halo, ready (Video runs on Halo only):

![Halo](screens/halo.png)

Recording (`test_a_tap_records_frame_after_frame` in [test_video.py](test_video.py);
the emulator's camera is instant, so it counts far more frames than Halo
does):

![Halo, recording](screens/halo-recording.png)

Stopped, the clip on its way to the phone
(`test_a_second_tap_stops_and_tells_what_was_sent`):

![Halo, stopped](screens/halo-sent.png)

A frame the camera or the link did not take is counted in place of
`tap = stop` (`test_a_frame_the_camera_fails_is_counted_lost`):

![Halo, a frame lost](screens/halo-lost.png)

Left while recording: the menu, with the red dot in the top bar
(`test_left_recording_it_goes_on_in_the_background`):

![Halo, in the background](screens/halo-background.png)

## How it works

Video is an `app` module that stays in the background while it records
and is closed when stopped
([PROTOCOL.md, Modules](../../docs/PROTOCOL.md#modules)). The code is
[video.lua](video.lua); the camera is its Halo part's.

- **The screen.** Three rows, what the round display holds: `tap =
  record`, or `no host` with no phone connected; while recording `REC
  m:ss`, the frames sent, and `tap = stop` or how many were lost; after a
  clip, `sent N frames` over `tap = record`.
- **A single tap** starts a clip, and stops it while it records. A start
  needs the phone: with none, nothing happens.
- **Recording.** Each `tick()` takes a frame and sends it: `PHOTO_FROM`
  `[0x1A, 254]`, then the JPEG in `0x07` chunks and a final `0x08`, as
  Camera's photos go. At `Max` frame rate, Video pipelines capture and
  Bluetooth send: once a JPEG is ready it is read into Halo's RAM, the
  next capture is triggered immediately on Halo's camera thread, and the
  current JPEG streams over a 7.5 ms BLE connection interval (restored on
  stop) while the next frame is already capturing. The display refreshes
  once a second while recording so OLED redraws do not stall frames.
  Smaller resolutions downscale on Halo in `libmpix` (`resize_subsample`)
  before JPEG encode for higher frame rates. Each frame is released after
  sending (`collectgarbage('step')`), so the heap does not grow with the
  clip (`test_its_memory_does_not_grow_with_the_clip`).
- **A double tap** goes back. A clip going on stays in the background,
  with the red dot in the top bar; glaz ticks it once a second there
  (`BG_TICK_PERIOD`), so a clip off screen has a frame a second. On
  screen, `APP_TIMEOUT` never closes a clip going on (`busy()`); a
  stopped Video is closed by it, and by a double tap, and puts the camera
  to sleep (unless Time series, in the background, is using it).
- **The link lost** ends the clip on the glasses; the phone keeps what
  came and makes its MP4 too.
- **A failed frame** is counted as lost and the camera is woken again
  for the next one (another module may have put it to sleep).
- **Messages** ([PROTOCOL.md, Video](../../docs/PROTOCOL.md#video)):
  `VIDEO` `[0x34, 1]` when a clip begins, `[0x34, 0]` when it ends, the
  frames between them.

### The phone

- **Saving.** `VideoService`
  ([videos.dart](../../flutter-glaz/lib/services/videos.dart)) saves each
  frame as it comes, named by its number and when it came, in the app's
  own folder; the first, turned upright, is the clip's poster.
- **The MP4.** When the clip ends (`[0x34, 0]`, the link lost, or 30 s
  with no frame) the phone makes an MP4 of the frames, each shown for as
  long as it took the next to come, the last for a second, and deletes
  the frames. On Android that is Android's own H.264 encoder and muxer
  (`MediaCodec`, `MediaMuxer`,
  [VideoMaker.kt](../../flutter-glaz/android/app/src/main/kotlin/dev/monkeyglaz/app/VideoMaker.kt)):
  nothing added to the APK. Halo's camera is mounted upright, so frames
  and MP4s keep 0-degree rotation. On the Linux desktop app it is
  `ffmpeg`, when it is on the PATH. Where no MP4 can be made, the frames
  stay, and the list offers *Make MP4* again.
- **Where.** The MP4s go to the shared `Movies/monkey-glaz` on Android, one
  folder a day (`2026-12-26/2026-12-26 22-50-01.mp4`, by when the clip
  began), so the phone's gallery shows them too; elsewhere the app's own
  folder (`photo_dir.dart`).
- **The list.** Photos > Videos
  ([videos_screen.dart](../../flutter-glaz/lib/screens/videos_screen.dart)):
  the clips by day, newest first, each with its poster, length, *Share*
  and *Delete*; a tap plays it. A clip coming in or being made shows
  above them.
- **Settings**, monkey-glaz > Menu > Video
  ([glasses_menu.dart](../../flutter-glaz/lib/glasses_menu.dart)):
  - `resolution`: `640x480 (full)` (default, sensor max),
    `480x352 (faster)`, `320x240 (fast)`, or `192x144 (potato)`,
    downscaled in `libmpix` before JPEG encode.
  - `quality`: Very low, Low, Medium (default), High, or Very high.
    Higher is sharper; lower sends more frames a second.
  - `fps`: `Max (fastest BLE)` (default, pipelined capture + 7.5 ms BLE
    interval), `2 fps`, `1 fps`, or `0.5 fps`.
- **Services**: *Videos* in monkey-glaz > More > Services switches the saving
  off; the frames are then dropped.

### Frame and Halo

Video runs on Halo only. [video.halo.lua](video.halo.lua) takes the
frames with `glaz_cam` (Noa's pipeline); there is no Frame part, so the
phone neither uploads it to Frame nor lists it there
([DEVICES.md](../../docs/DEVICES.md)), and nothing of it is on Frame's
path: Frame's heap is full. Halo streams it from the phone whatever its
size ([HALO.md, Thin client](../../docs/HALO.md)), so it takes no room on
Halo until it is opened.

## Files

- [video.lua](video.lua) -- the module.
- [video.halo.lua](video.halo.lua) -- Halo's part: the camera.
- [test_video.py](test_video.py) -- the tests, on emulated Halo: the
  screen, the frames and their messages, the quality, the background, the
  link lost, a failed frame, memory, and Video streamed from the phone.
