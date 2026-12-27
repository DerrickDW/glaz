import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:glaz/frame/link.dart';
import 'package:glaz/frame/model.dart';
import 'package:glaz/frame/upload.dart';
import 'package:glaz/glasses_menu.dart';
import 'package:glaz/services/app_stream.dart';
import 'package:glaz/settings.dart';

/// The files back out of [appCodeBytes], as glaz_stream.halo.lua reads
/// them: '>s1s4' each.
List<(String, String)> unpack(Uint8List code) {
  final out = <(String, String)>[];
  final d = ByteData.sublistView(code);
  var at = 0;
  while (at < code.length) {
    final n = code[at];
    final name = ascii.decode(code.sublist(at + 1, at + 1 + n));
    at += 1 + n;
    final len = d.getUint32(at);
    out.add((name, ascii.decode(code.sublist(at + 4, at + 4 + len))));
    at += 4 + len;
  }
  return out;
}

/// APP_FETCH for piece [i] of [name], as the glasses send it.
List<int> fetch(String name, int i) => [
  0x33,
  i >> 8,
  i & 0xFF,
  ...ascii.encode(name),
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('an app\'s files go as name and text, each', () {
    final code = appCodeBytes([
      ('t.halo.lua', 'return 1', null),
      ('t.lua', 'x' * 70000, null),
    ]);
    expect(unpack(code), [('t.halo.lua', 'return 1'), ('t.lua', 'x' * 70000)]);
  });

  test('pieces: a MODULE_CALL to the app, under 4 KB each', () {
    final code = Uint8List.fromList(List.generate(7000, (i) => i & 0xFF));
    expect(appCodePieces(code), 3);
    final got = <int>[];
    for (var i = 0; i < 3; i++) {
      final m = appCodeMessage('translate', code, i);
      expect(ascii.decode(m.sublist(0, 10)), 'translate\n');
      expect(m[10], appCodeMark);
      final d = ByteData.sublistView(Uint8List.fromList(m));
      expect(d.getUint16(11), i);
      expect(d.getUint16(13), 3);
      expect(m.length, lessThan(4096));
      got.addAll(m.sublist(15));
    }
    expect(got, code);
    // one that fits one piece is one, an empty one too
    expect(appCodePieces(Uint8List(appCodePiece)), 1);
    expect(appCodePieces(Uint8List(0)), 1);
  });

  test('an app the phone does not have: a count of 0', () {
    final m = appCodeMessage('nope', null, 0);
    expect(m, [...ascii.encode('nope\n'), appCodeMark, 0, 0, 0, 0]);
    // past the end: the same
    final past = appCodeMessage('t', Uint8List(10), 1);
    expect(past.sublist(5, 7), [0, 0]);
  });

  test('the stub Upload leaves in a streamed app\'s place', () {
    expect(appStub('translate'), (
      'translate.lua',
      "return require('glaz_stream')('translate','Translate')\n",
      null,
    ));
    // small enough for littlefs to keep inline: no block of its own
    for (final m in glassesMenu.expand((s) => s.modules)) {
      expect(
        appStub(m.id).$2.length,
        lessThanOrEqualTo(haloInlineMax),
        reason: m.id,
      );
    }
  });

  group('AppStream', () {
    late Settings settings;
    late AppStream stream;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      settings = await Settings.load();
      stream = AppStream(FrameLink(), settings);
      await stream.load();
    });

    test('knows each Halo app\'s size and where it is kept', () {
      expect(stream.sizes['translate'], greaterThan(haloResidentMax));
      expect(stream.kept('translate'), isFalse);
      expect(stream.kept('stopwatch'), isTrue);
      settings.setKeepOnGlasses('translate', true);
      expect(stream.kept('translate'), isTrue);
    });

    test('answers APP_FETCH with the piece asked for', () async {
      final files = await appFiles(rootBundle, 'translate', GlassesModel.halo);
      final code = appCodeBytes(files);
      expect(unpack(code).map((f) => f.$1), [
        'translate.halo.lua',
        'translate.lua',
      ]);
      final n = appCodePieces(code);
      expect(n, greaterThan(1));
      final got = <int>[];
      for (var i = 0; i < n; i++) {
        final m = (await stream.codeFor(fetch('translate', i)))!;
        expect(m.sublist(0, 11), [...ascii.encode('translate\n'), 0]);
        expect(m.sublist(13, 15), [0, n]);
        got.addAll(m.sublist(15));
      }
      expect(got, code);
    });

    test('an app it does not have, or no app, is said so', () async {
      final m = (await stream.codeFor(fetch('reader', 0)))!; // Frame's only
      expect(m.sublist(m.length - 4), [0, 0, 0, 0]);
      expect(await stream.codeFor([0x33, 0]), isNull);
    });
  });
}
