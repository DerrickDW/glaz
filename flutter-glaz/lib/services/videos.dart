import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../frame/link.dart';
import '../frame/protocol.dart';
import '../settings.dart';
import 'glaz_log.dart';
import 'photos.dart' show withOrientation;

String _two(int n) => n.toString().padLeft(2, '0');
String _day(DateTime t) => '${t.year}-${_two(t.month)}-${_two(t.day)}';

/// The name of a clip started at [t], without an extension:
/// '2026-12-26 22-50-01', its MP4's and its frames' folder's.
String clipName(DateTime t) =>
    '${_day(t)} ${_two(t.hour)}-${_two(t.minute)}-${_two(t.second)}';

final _clipPattern = RegExp(
  r'^(\d{4})-(\d\d)-(\d\d) (\d\d)-(\d\d)-(\d\d)(\.mp4)?$',
);

/// When a clip started, read back from its name (an MP4's, or its frames'
/// folder's); null for other names.
DateTime? clipTime(FileSystemEntity e) {
  final m = _clipPattern.firstMatch(_name(e));
  if (m == null) return null;
  final n = [for (var i = 1; i <= 6; i++) int.parse(m[i]!)];
  return DateTime(n[0], n[1], n[2], n[3], n[4], n[5]);
}

String _name(FileSystemEntity e) =>
    e.uri.pathSegments.lastWhere((s) => s.isNotEmpty, orElse: () => '');

/// A frame of a clip, and when it came, from the clip's start.
typedef VideoFrame = ({File file, Duration at});

/// The name of frame [i] of a clip, come [at] after its start:
/// '00001 0001234.jpg', the number then the milliseconds. Names sort in
/// the order the frames came, and keep when they did.
String frameName(int i, Duration at) =>
    '${i.toString().padLeft(5, '0')} '
    '${at.inMilliseconds.toString().padLeft(7, '0')}.jpg';

final _framePattern = RegExp(r'^\d{5} (\d{7})\.jpg$');

/// A frame file's time, read back from its name ([frameName]).
Duration? frameTime(File f) {
  final m = _framePattern.firstMatch(_name(f));
  return m == null ? null : Duration(milliseconds: int.parse(m[1]!));
}

/// How long an MP4 plays: its movie header's duration ('moov' > 'mvhd');
/// null for a file that is not one, or cut short.
Future<Duration?> mp4Length(File file) async {
  final f = await file.open();
  try {
    final length = await f.length();
    // the boxes from [from] to [to]: the offset of the one named [want]
    Future<(int, int)?> find(String want, int from, int to) async {
      var at = from;
      while (at + 8 <= to) {
        await f.setPosition(at);
        final head = ByteData.sublistView(await f.read(16));
        if (head.lengthInBytes < 8) return null;
        var size = head.getUint32(0);
        var body = 8;
        if (size == 1 && head.lengthInBytes >= 16) {
          size = head.getUint64(8);
          body = 16;
        } else if (size == 0) {
          size = to - at;
        }
        if (size < body) return null;
        final type = String.fromCharCodes(
          head.buffer.asUint8List(head.offsetInBytes + 4, 4),
        );
        if (type == want) return (at + body, at + size);
        at += size;
      }
      return null;
    }

    final moov = await find('moov', 0, length);
    if (moov == null) return null;
    final mvhd = await find('mvhd', moov.$1, moov.$2);
    if (mvhd == null) return null;
    await f.setPosition(mvhd.$1);
    final b = ByteData.sublistView(await f.read(32));
    if (b.lengthInBytes < 20) return null;
    final (scale, units) = b.getUint8(0) == 1
        ? (b.getUint32(20), b.getUint64(24))
        : (b.getUint32(12), b.getUint32(16));
    if (scale == 0) return null;
    return Duration(microseconds: units * 1000000 ~/ scale);
  } catch (_) {
    return null;
  } finally {
    await f.close();
  }
}

/// One clip on the phone: its MP4, or, until one is made, its frames.
class VideoClip {
  VideoClip(this.at, {this.file, this.frames, this.length, this.count = 0});
  final DateTime at;

  /// The MP4; null while there are only frames.
  final File? file;

  /// Its frames, when no MP4 was made of them: there is no way to make one
  /// here, or it failed.
  final Directory? frames;

  /// How long it plays; null where that is not known.
  final Duration? length;

  /// How many frames it has, where it is still frames.
  final int count;

  bool get made => file != null;
}

/// Makes an MP4 of a clip's frames: Android's own encoder
/// ([AndroidVideoMaker]) or, on a computer, ffmpeg ([FfmpegVideoMaker]).
abstract class VideoMaker {
  /// Makes [out], an MP4 of [frames] (JPEGs as the glasses' camera sends
  /// them, on their side), each shown from its time, the last until [end].
  /// True once it is there.
  Future<bool> make(List<VideoFrame> frames, Duration end, File out);

  /// This machine's, or null where there is none.
  static Future<VideoMaker?> platform() async {
    if (kIsWeb) return null;
    if (Platform.isAndroid) return AndroidVideoMaker();
    if (await FfmpegVideoMaker.available()) return FfmpegVideoMaker();
    return null;
  }
}

/// The camera is mounted turned by 90 degrees: the picture is turned back
/// by 90 counterclockwise to be shown, as the photos' Exif says
/// (photos.dart, withOrientation).
const videoRotation = 270;

/// "glaz/video" (android/.../VideoMaker.kt): MediaCodec's H.264 encoder
/// and MediaMuxer. Android's own, so nothing added to the APK; the
/// rotation goes in the MP4 as a hint, the picture kept as it came.
class AndroidVideoMaker implements VideoMaker {
  static const _calls = MethodChannel('glaz/video');

  @override
  Future<bool> make(List<VideoFrame> frames, Duration end, File out) async {
    try {
      return await _calls.invokeMethod<bool>('make', {
            'frames': [for (final f in frames) f.file.path],
            'times': [for (final f in frames) f.at.inMicroseconds],
            'end': end.inMicroseconds,
            'out': out.path,
            'rotation': videoRotation,
          }) ??
          false;
    } catch (e) {
      glazLog(LogKind.task, 'Video: $e', problem: true);
      return false;
    }
  }
}

/// ffmpeg on the PATH, for the Linux desktop app: the concat demuxer
/// takes each frame's time as it came.
class FfmpegVideoMaker implements VideoMaker {
  FfmpegVideoMaker({this.ffmpeg = 'ffmpeg'});
  final String ffmpeg;

  static Future<bool> available({String ffmpeg = 'ffmpeg'}) async {
    try {
      return (await Process.run(ffmpeg, ['-version'])).exitCode == 0;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> make(List<VideoFrame> frames, Duration end, File out) async {
    if (frames.isEmpty) return false;
    final list = File('${out.path}.txt');
    String quoted(String p) => "'${p.replaceAll("'", r"'\''")}'";
    String seconds(Duration d) => (d.inMicroseconds / 1e6).toStringAsFixed(3);
    final lines = <String>[];
    for (var i = 0; i < frames.length; i++) {
      final next = i + 1 < frames.length ? frames[i + 1].at : end;
      final shown = next - frames[i].at;
      lines
        ..add('file ${quoted(frames[i].file.absolute.path)}')
        ..add(
          'duration ${seconds(shown > Duration.zero ? shown : const Duration(milliseconds: 100))}',
        );
    }
    // the demuxer takes the last duration only with the file again after it
    lines.add('file ${quoted(frames.last.file.absolute.path)}');
    await list.writeAsString('${lines.join('\n')}\n');
    try {
      final r = await Process.run(ffmpeg, [
        '-y',
        '-loglevel',
        'error',
        '-f',
        'concat',
        '-safe',
        '0',
        '-i',
        list.path,
        '-vf',
        'transpose=2,scale=trunc(iw/2)*2:trunc(ih/2)*2',
        '-fps_mode',
        'vfr',
        '-pix_fmt',
        'yuv420p',
        '-movflags',
        '+faststart',
        out.path,
      ]);
      if (r.exitCode != 0) {
        glazLog(LogKind.task, 'Video: ffmpeg: ${r.stderr}', problem: true);
      }
      return r.exitCode == 0 && await out.exists();
    } catch (e) {
      glazLog(LogKind.task, 'Video: $e', problem: true);
      return false;
    } finally {
      if (await list.exists()) await list.delete();
    }
  }
}

/// The clips on the phone (docs/PROTOCOL.md, "Video"). The MP4s one folder
/// a day, like the photos:
///
///     root/2026-12-26/2026-12-26 22-50-01.mp4
///
/// While a clip comes in, and where no MP4 could be made of it, its
/// frames are in the app's own folder, each named by when it came
/// ([frameName]); the first, turned upright, is kept as its poster:
///
///     work/2026-12-26 22-50-01/00001 0000000.jpg
///     posters/2026-12-26 22-50-01.jpg
///
/// The folders are the whole state: [list] reads them back.
class VideoStore extends ChangeNotifier {
  VideoStore(this.root, this.work, this.posters);

  final Directory root;
  final Directory work;
  final Directory posters;

  void refresh() => notifyListeners();

  /// The folder for the frames of a clip started at [at].
  Directory framesDir(DateTime at) => Directory('${work.path}/${clipName(at)}');

  /// Where the MP4 of a clip started at [at] goes.
  File mp4(DateTime at) => File('${root.path}/${_day(at)}/${clipName(at)}.mp4');

  /// The poster of the clip started at [at]: its first frame, upright.
  File poster(DateTime at) => File('${posters.path}/${clipName(at)}.jpg');

  Future<File> saveFrame(
    Directory clip,
    int i,
    Uint8List jpeg,
    Duration at,
  ) async {
    await clip.create(recursive: true);
    final file = File('${clip.path}/${frameName(i, at)}');
    await file.writeAsBytes(jpeg);
    if (i == 1) {
      final start = clipTime(clip);
      if (start != null) {
        final p = poster(start);
        await p.parent.create(recursive: true);
        await p.writeAsBytes(withOrientation(jpeg));
      }
    }
    return file;
  }

  /// The frames in [clip], in the order they came.
  Future<List<VideoFrame>> frames(Directory clip) async {
    if (!await clip.exists()) return [];
    final out = <VideoFrame>[];
    await for (final e in clip.list()) {
      if (e is! File) continue;
      final at = frameTime(e);
      if (at != null) out.add((file: e, at: at));
    }
    out.sort((a, b) => _name(a.file).compareTo(_name(b.file)));
    return out;
  }

  /// Every clip, newest first: the MP4s, and the frames of those not made
  /// into one, but [except] (the one coming in now).
  Future<List<VideoClip>> list({Directory? except}) async {
    final out = <VideoClip>[];
    if (await root.exists()) {
      await for (final e in root.list(recursive: true)) {
        final at = clipTime(e);
        if (e is! File || at == null || !e.path.endsWith('.mp4')) continue;
        out.add(VideoClip(at, file: e, length: await mp4Length(e)));
      }
    }
    if (await work.exists()) {
      await for (final e in work.list()) {
        final at = clipTime(e);
        if (e is! Directory || at == null || e.path == except?.path) continue;
        final frames = await this.frames(e);
        if (frames.isEmpty) continue;
        out.add(
          VideoClip(
            at,
            frames: e,
            length: frames.last.at,
            count: frames.length,
          ),
        );
      }
    }
    out.sort((a, b) => b.at.compareTo(a.at));
    return out;
  }

  /// Makes the MP4 of the frames in [clip], with [maker], the last shown
  /// until [end] (by default a second after it came). Its frames go once
  /// it is made; they stay where it could not be. The MP4, or null.
  Future<File?> make(Directory clip, VideoMaker? maker, {Duration? end}) async {
    final at = clipTime(clip);
    final frames = await this.frames(clip);
    if (at == null || frames.isEmpty) {
      if (await clip.exists() && frames.isEmpty) {
        await clip.delete(recursive: true);
      }
      notifyListeners();
      return null;
    }
    if (maker == null) return null;
    final last = frames.last.at + const Duration(seconds: 1);
    final until = end == null || end < frames.last.at ? last : end;
    final tmp = File('${work.path}/${clipName(at)}.mp4');
    File? made;
    if (await maker.make(frames, until, tmp)) {
      final target = mp4(at);
      await target.parent.create(recursive: true);
      // not rename: the two may be on different file systems
      await tmp.copy(target.path);
      await tmp.delete();
      await clip.delete(recursive: true);
      made = target;
    } else if (await tmp.exists()) {
      await tmp.delete();
    }
    notifyListeners();
    return made;
  }

  Future<void> delete(VideoClip c) async {
    final file = c.file;
    if (file != null && await file.exists()) {
      await file.delete();
      final day = file.parent;
      try {
        if (await day.exists() && await day.list().isEmpty) await day.delete();
      } on FileSystemException {
        // not empty, or already gone
      }
    }
    final frames = c.frames;
    if (frames != null && await frames.exists()) {
      await frames.delete(recursive: true);
    }
    final p = poster(c.at);
    if (await p.exists()) await p.delete();
    notifyListeners();
  }
}

/// Receives the clips Video sends (docs/PROTOCOL.md, "Video"): saves each
/// frame as it comes, and makes the MP4 when the clip ends.
class VideoService extends ChangeNotifier {
  VideoService(
    this.link,
    this.settings,
    this.store, {
    this.maker,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now {
    link.events.listen(onMessage);
    // the glasses gone mid-clip: an MP4 of what came
    link.addListener(() {
      if (!link.connected) _end();
    });
  }

  final FrameLink link;
  final Settings settings;
  final VideoStore store;

  /// Null where no MP4 can be made: the frames are kept.
  VideoMaker? maker;
  final DateTime Function() _now;

  /// A clip with no frame for this long has ended: the glasses restarted,
  /// say, and never said so.
  static const idle = Duration(seconds: 30);

  /// The clip coming in: when it began, and where its frames go.
  DateTime? started;
  Directory? _dir;
  int frames = 0;
  Timer? _idle;

  /// The frame coming in; null when the photo coming in is not one.
  BytesBuilder? _frame;
  Future<void> _work = Future.value();

  /// A clip is coming in now.
  bool get recording => started != null;

  /// The frames of the clip coming in, not to be listed as one.
  Directory? get incoming => _dir;

  /// Clips being made into MP4s.
  int making = 0;

  @visibleForTesting
  void onMessage(List<int> m) {
    if (m.isEmpty) return;
    switch (m[0]) {
      case video:
        _end();
        if (m.length > 1 && m[1] == 1) _begin();
      case photoFrom:
        _frame = m.length > 1 && m[1] == photoForVideo
            ? BytesBuilder(copy: false)
            : null;
      case photoChunk:
        _frame?.add(m.sublist(1));
      case photoEnd:
        final frame = _frame;
        if (frame == null) return;
        _frame = null;
        frame.add(m.sublist(1));
        // a frame with no beginning: the phone started mid-clip
        if (!recording) _begin();
        final dir = _dir;
        final start = started;
        if (dir == null || start == null) return;
        final i = ++frames;
        final jpeg = frame.takeBytes();
        final at = _now().difference(start);
        _wait();
        _work = _work
            .then((_) async {
              await store.saveFrame(dir, i, jpeg, at);
            })
            .catchError((Object e) {
              glazLog(LogKind.task, 'Video: frame $i: $e', problem: true);
            });
        notifyListeners();
    }
  }

  void _begin() {
    if (!settings.serviceOn('videos')) return;
    final at = started = _now();
    _dir = store.framesDir(at);
    frames = 0;
    _wait();
    notifyListeners();
  }

  void _wait() {
    _idle?.cancel();
    _idle = Timer(idle, _end);
  }

  void _end() {
    _idle?.cancel();
    _idle = null;
    final dir = _dir;
    final start = started;
    if (dir == null || start == null) return;
    final end = _now().difference(start);
    _dir = null;
    started = null;
    frames = 0;
    making++;
    _work = _work
        .then((_) async {
          final made = await store.make(dir, maker, end: end);
          if (made != null) {
            glazLog(LogKind.task, 'Video: ${_name(made)}');
          } else if (maker == null) {
            glazLog(LogKind.task, 'Video: frames kept, no MP4 here');
          }
        })
        .catchError((Object e) {
          glazLog(LogKind.task, 'Video: $e', problem: true);
        })
        .whenComplete(() {
          making--;
          notifyListeners();
        });
    notifyListeners();
  }

  /// Makes the MP4 of [clip], kept as frames; true once it is made.
  Future<bool> remake(VideoClip clip) async {
    final dir = clip.frames;
    if (dir == null) return false;
    making++;
    notifyListeners();
    try {
      final done = _work.then((_) => store.make(dir, maker));
      _work = done.then((_) {}, onError: (_) {});
      return await done != null;
    } finally {
      making--;
      notifyListeners();
    }
  }

  /// Waits for what came to be on disk, and the MP4s to be made.
  Future<void> flush() => _work;
}
