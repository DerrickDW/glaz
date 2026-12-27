import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:glaz/frame/link.dart';
import 'package:glaz/frame/protocol.dart';
import 'package:glaz/services/photos.dart';
import 'package:glaz/services/videos.dart';
import 'package:glaz/settings.dart';

/// A JPEG as the glasses' camera sends one, [w] by [h], of one grey.
Uint8List jpeg({int w = 64, int h = 48, int grey = 128}) {
  final picture = img.Image(width: w, height: h);
  img.fill(picture, color: img.ColorRgb8(grey, grey, grey));
  return img.encodeJpg(picture);
}

/// A MP4 maker that keeps what it was asked and writes a stand-in.
class FakeMaker implements VideoMaker {
  FakeMaker({this.works = true});
  final bool works;
  final asked = <(List<VideoFrame>, Duration)>[];

  @override
  Future<bool> make(List<VideoFrame> frames, Duration end, File out) async {
    asked.add((frames, end));
    if (works) await out.writeAsBytes([0, 0, 0, 8, ...'free'.codeUnits]);
    return works;
  }
}

void main() {
  late Directory tmp;
  late VideoStore store;
  late Settings settings;
  late DateTime now;
  final start = DateTime(2026, 12, 26, 22, 50, 1);

  VideoService service({VideoMaker? maker}) =>
      VideoService(FrameLink(), settings, store, maker: maker, now: () => now);

  /// A frame from the glasses, as Video sends it: PHOTO_FROM 254, then the
  /// JPEG in chunks.
  void frame(VideoService v, Uint8List jpeg) {
    v.onMessage([photoFrom, photoForVideo]);
    for (var i = 0; i < jpeg.length; i += 200) {
      final last = i + 200 >= jpeg.length;
      v.onMessage([
        last ? photoEnd : photoChunk,
        ...jpeg.sublist(i, last ? jpeg.length : i + 200),
      ]);
    }
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    settings = await Settings.load();
    tmp = Directory.systemTemp.createTempSync('glaz_video');
    store = VideoStore(
      Directory('${tmp.path}/videos'),
      Directory('${tmp.path}/frames'),
      Directory('${tmp.path}/posters'),
    );
    now = start;
  });

  tearDown(() => tmp.deleteSync(recursive: true));

  test('names keep when a clip began and when each frame came', () {
    expect(clipName(start), '2026-12-26 22-50-01');
    expect(clipTime(File('x/2026-12-26 22-50-01.mp4')), start);
    expect(clipTime(Directory('x/2026-12-26 22-50-01')), start);
    expect(clipTime(File('x/notes.mp4')), isNull);
    const at = Duration(milliseconds: 1234);
    expect(frameName(7, at), '00007 0001234.jpg');
    expect(frameTime(File('x/${frameName(7, at)}')), at);
    expect(frameTime(File('x/photo.jpg')), isNull);
  });

  test('a clip is saved frame by frame and made into an MP4', () async {
    final maker = FakeMaker();
    final v = service(maker: maker);
    v.onMessage([video, 1]);
    expect(v.recording, isTrue);
    for (var i = 0; i < 3; i++) {
      now = start.add(Duration(milliseconds: 500 * i + 400));
      frame(v, jpeg(grey: 60 * i));
    }
    expect(v.frames, 3);
    now = start.add(const Duration(seconds: 2));
    v.onMessage([video, 0]);
    expect(v.recording, isFalse);
    await v.flush();

    final mp4 = File('${tmp.path}/videos/2026-12-26/2026-12-26 22-50-01.mp4');
    expect(mp4.existsSync(), isTrue);
    final (frames, end) = maker.asked.single;
    expect(frames.map((f) => f.at.inMilliseconds), [400, 900, 1400]);
    expect(end, const Duration(seconds: 2));
    // the frames go once it is made; the poster, the first upright, stays
    expect(
      Directory('${tmp.path}/frames/2026-12-26 22-50-01').existsSync(),
      isFalse,
    );
    final poster = store.poster(start).readAsBytesSync();
    expect(poster, withOrientation(jpeg(grey: 0)));

    final clips = await store.list();
    expect(clips.single.at, start);
    expect(clips.single.made, isTrue);
    expect(clips.single.file!.path, mp4.path);
  });

  test('its frames are not Photos\' to keep', () async {
    final photos = PhotoService(
      FrameLink(),
      settings,
      PhotoStore(Directory('${tmp.path}/photos')),
    );
    photos.onMessage([photoFrom, photoForVideo]);
    photos.onMessage([photoEnd, ...jpeg()]);
    await photos.flush();
    expect(photos.received, 0);
    expect(Directory('${tmp.path}/photos').existsSync(), isFalse);
  });

  test('a photo that is no frame is not taken for one', () async {
    final v = service(maker: FakeMaker());
    v.onMessage([video, 1]);
    v.onMessage([photoFrom, 0]); // Camera's
    v.onMessage([photoEnd, ...jpeg()]);
    expect(v.frames, 0);
    v.onMessage([photoFrom, photoForTranslate]);
    v.onMessage([photoEnd, ...jpeg()]);
    expect(v.frames, 0);
    v.onMessage([video, 0]);
    await v.flush();
    expect(await store.list(), isEmpty);
  });

  test(
    'where no MP4 can be made the frames are kept, and made later',
    () async {
      final v = service();
      v.onMessage([video, 1]);
      now = start.add(const Duration(milliseconds: 300));
      frame(v, jpeg());
      now = start.add(const Duration(milliseconds: 800));
      frame(v, jpeg());
      v.onMessage([video, 0]);
      await v.flush();

      var clips = await store.list();
      expect(clips.single.made, isFalse);
      expect(clips.single.count, 2);
      expect(clips.single.length, const Duration(milliseconds: 800));

      final maker = FakeMaker();
      v.maker = maker;
      expect(await v.remake(clips.single), isTrue);
      // the last held a second, as nothing said when the clip ended
      expect(maker.asked.single.$2, const Duration(milliseconds: 1800));
      clips = await store.list();
      expect(clips.single.made, isTrue);
    },
  );

  test('a maker that fails leaves the frames', () async {
    final v = service(maker: FakeMaker(works: false));
    v.onMessage([video, 1]);
    frame(v, jpeg());
    v.onMessage([video, 0]);
    await v.flush();
    final clips = await store.list();
    expect(clips.single.made, isFalse);
    expect(clips.single.count, 1);
    expect(Directory('${tmp.path}/videos').existsSync(), isFalse);
  });

  test('a frame with no beginning starts a clip; a new one ends it', () async {
    final maker = FakeMaker();
    final v = service(maker: maker);
    frame(v, jpeg()); // the phone started mid-clip
    expect(v.recording, isTrue);
    expect(v.frames, 1);
    now = start.add(const Duration(seconds: 5));
    v.onMessage([video, 1]);
    expect(v.recording, isTrue);
    await v.flush();
    expect(maker.asked, hasLength(1));
    expect(await store.list(), hasLength(1));
    v.onMessage([video, 0]);
    await v.flush();
  });

  test('a clip with no frames leaves nothing', () async {
    final v = service(maker: FakeMaker());
    v.onMessage([video, 1]);
    v.onMessage([video, 0]);
    await v.flush();
    expect(await store.list(), isEmpty);
    expect(
      Directory('${tmp.path}/frames/2026-12-26 22-50-01').existsSync(),
      isFalse,
    );
  });

  test('with Videos switched off nothing is kept', () async {
    settings.setService('videos', false);
    final v = service(maker: FakeMaker());
    v.onMessage([video, 1]);
    frame(v, jpeg());
    v.onMessage([video, 0]);
    await v.flush();
    expect(v.recording, isFalse);
    expect(await store.list(), isEmpty);
  });

  test('deleting a clip takes its MP4, poster and day folder', () async {
    final v = service(maker: FakeMaker());
    v.onMessage([video, 1]);
    frame(v, jpeg());
    v.onMessage([video, 0]);
    await v.flush();
    final clip = (await store.list()).single;
    await store.delete(clip);
    expect(await store.list(), isEmpty);
    expect(store.poster(start).existsSync(), isFalse);
    expect(Directory('${tmp.path}/videos/2026-12-26').existsSync(), isFalse);
  });

  group('ffmpeg', () {
    late bool there;
    setUpAll(() async => there = await FfmpegVideoMaker.available());

    test('makes an MP4 that plays as long as the clip', () async {
      if (!there) {
        markTestSkipped('no ffmpeg here');
        return;
      }
      final v = service(maker: FfmpegVideoMaker());
      v.onMessage([video, 1]);
      for (var i = 0; i < 4; i++) {
        now = start.add(Duration(milliseconds: 400 * i));
        frame(v, jpeg(grey: 50 * i));
      }
      now = start.add(const Duration(milliseconds: 2500));
      v.onMessage([video, 0]);
      await v.flush();
      final clip = (await store.list()).single;
      expect(clip.made, isTrue);
      final length = clip.length!;
      expect(length.inMilliseconds, closeTo(2500, 150));
      // turned upright: the camera's 64 x 48 is shown 48 x 64
      final probe = await Process.run('ffprobe', [
        '-v',
        'error',
        '-select_streams',
        'v:0',
        '-show_entries',
        'stream=width,height',
        '-of',
        'csv=p=0',
        clip.file!.path,
      ]);
      expect((probe.stdout as String).trim(), '48,64');
    });
  });

  test('mp4Length is null for what is no MP4', () async {
    final f = File('${tmp.path}/x.mp4')..writeAsBytesSync([1, 2, 3]);
    expect(await mp4Length(f), isNull);
  });
}
