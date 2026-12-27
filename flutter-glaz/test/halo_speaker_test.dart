import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:glaz/frame/halo_speaker.dart';
import 'package:glaz/frame/link.dart';
import 'package:glaz/services/glasses_lua.dart';

/// A 16-bit PCM WAV of a [hz] tone, [channels] the same, at [rate].
Uint8List wavTone({
  int hz = 440,
  int rate = 24000,
  int channels = 2,
  int ms = 100,
  bool sizeLeftOut = false,
}) {
  final frames = rate * ms ~/ 1000;
  final data = frames * channels * 2;
  final b = ByteData(44 + data);
  void tag(int at, String s) {
    for (var i = 0; i < 4; i++) {
      b.setUint8(at + i, s.codeUnitAt(i));
    }
  }

  tag(0, 'RIFF');
  b.setUint32(4, 36 + data, Endian.little);
  tag(8, 'WAVE');
  tag(12, 'fmt ');
  b.setUint32(16, 16, Endian.little);
  b.setUint16(20, 1, Endian.little);
  b.setUint16(22, channels, Endian.little);
  b.setUint32(24, rate, Endian.little);
  b.setUint32(28, rate * channels * 2, Endian.little);
  b.setUint16(32, channels * 2, Endian.little);
  b.setUint16(34, 16, Endian.little);
  tag(36, 'data');
  b.setUint32(40, sizeLeftOut ? 0 : data, Endian.little);
  for (var i = 0; i < frames; i++) {
    final v = (8000 * math.sin(2 * math.pi * hz * i / rate)).round();
    for (var c = 0; c < channels; c++) {
      b.setInt16(44 + (i * channels + c) * 2, v, Endian.little);
    }
  }
  return b.buffer.asUint8List();
}

/// Halo, connected, with AUDIO RX: what is written to it.
class SpeakerLink extends FrameLink {
  final written = <int>[];
  bool up = true;

  @override
  bool get connected => up;

  @override
  bool get hasHaloAudio => true;

  @override
  Future<void> writeHaloAudio(Uint8List chunk) async =>
      written.add(chunk.length);
}

class FakeLua extends GlassesLua {
  FakeLua(super.link);
  final ran = <String>[];

  @override
  Future<LuaAnswer> run(String code) async {
    ran.add(code);
    return const LuaAnswer(true, '');
  }
}

void main() {
  test('a beep is 16-bit LE mono PCM of the asked length', () {
    final pcm = haloBeepPcm(hz: 440, ms: 100, rate: 8000);
    expect(pcm.length, 8000 * 100 ~/ 1000 * 2);
    // not silent
    expect(pcm.any((b) => b != 0), isTrue);
  });

  group('pcmFromWav', () {
    test('stereo 24 kHz becomes mono at the rate asked, the tone kept', () {
      final pcm = pcmFromWav(wavTone(), 8000)!;
      expect(pcm.length, 800 * 2);
      final b = ByteData.sublistView(pcm);
      var peak = 0;
      for (var i = 100; i < 700; i++) {
        peak = math.max(peak, b.getInt16(i * 2, Endian.little).abs());
      }
      expect(peak, closeTo(8000, 400));
    });

    test('what the new rate cannot hold is filtered out, not folded in', () {
      // 7 kHz would fold to 1 kHz at 8 kHz
      final pcm = pcmFromWav(wavTone(hz: 7000, channels: 1), 8000)!;
      final b = ByteData.sublistView(pcm);
      var peak = 0;
      for (var i = 100; i < 700; i++) {
        peak = math.max(peak, b.getInt16(i * 2, Endian.little).abs());
      }
      expect(peak, lessThan(800));
    });

    test('a data size left at 0 means the rest of the file', () {
      final pcm = pcmFromWav(wavTone(sizeLeftOut: true, channels: 1), 8000);
      expect(pcm!.length, 800 * 2);
    });

    test('not a WAV: null', () {
      expect(pcmFromWav(Uint8List.fromList(List.filled(64, 7)), 8000), isNull);
    });
  });

  group('play', () {
    late SpeakerLink link;
    late FakeLua lua;
    late DateTime now;
    late HaloSpeaker speaker;
    late List<int> aheadOfPlay;

    setUp(() {
      link = SpeakerLink();
      lua = FakeLua(link);
      now = DateTime(2026);
      final start = now;
      aheadOfPlay = [];
      speaker = HaloSpeaker(
        link,
        lua,
        now: () => now,
        sleep: (d) async {
          final played = now.difference(start).inMicroseconds * 16 ~/ 1000;
          aheadOfPlay.add(link.written.fold(0, (a, b) => a + b) - played);
          now = now.add(d);
          await Future<void>.delayed(Duration.zero);
        },
      );
    });

    test('all of it, as fast as it plays and a little ahead', () async {
      final pcm = Uint8List(16000 * 2); // 2 s at 8 kHz
      expect(await speaker.play(pcm), isTrue);
      expect(link.written.fold(0, (a, b) => a + b), pcm.length);
      expect(lua.ran.first, "require('glaz_speaker').start_pcm(8000)");
      expect(lua.ran.last, "require('glaz_speaker').stop()");
      // never more than the lead and a write ahead: Halo's buffer is 8 KB
      expect(aheadOfPlay.reduce(math.max), lessThan(4000 + 200 + 1));
      // and played out before the speaker is stopped
      expect(
        now.difference(DateTime(2026)),
        greaterThanOrEqualTo(const Duration(milliseconds: 2250)),
      );
    });

    test('stop cuts it short and stops the speaker', () async {
      final playing = speaker.play(Uint8List(16000 * 10));
      await pumpEventQueue();
      await speaker.stop();
      expect(await playing, isFalse);
      expect(link.written.fold(0, (a, b) => a + b), lessThan(16000 * 2));
      expect(lua.ran.where((c) => c.contains('stop()')), hasLength(1));
    });

    test('nothing without the link', () async {
      link.up = false;
      expect(await speaker.play(Uint8List(100)), isFalse);
      expect(lua.ran, isEmpty);
    });
  });
}
