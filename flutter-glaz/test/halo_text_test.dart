import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:glaz/frame/font.dart';
import 'package:glaz/frame/halo_text.dart';
import 'package:glaz/frame/model.dart';
import 'package:glaz/frame/protocol.dart';
import 'package:glaz/frame/upload.dart';
import 'package:glaz/screens/display_calibrate_screen.dart';
import 'package:glaz/services/assistant.dart';
import 'package:glaz/services/halo_font.dart';
import 'package:glaz/settings.dart';

import 'assistant_test.dart' show SentLink;

/// Keeps each message whole, bytes and all.
class BytesLink extends SentLink {
  final messages = <(int, List<int>)>[];

  @override
  Future<void> send(
    int code,
    List<int> payload, {
    bool duringTask = false,
    bool log = true,
  }) {
    messages.add((code, payload));
    return Future.value();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Uint8List bytes;
  late HaloGlyphs glyphs;

  setUpAll(() async {
    bytes = (await rootBundle.load(haloFontAsset)).buffer.asUint8List();
    glyphs = HaloGlyphs.parse(bytes)!;
  });

  tearDown(() {
    HaloText.font = HaloFont.clean;
    HaloText.glyphs = null;
    HaloText.scale = 100;
  });

  group('glyphs', () {
    test('the asset: printable ASCII, 16 px high, wider letters wider', () {
      expect(glyphs.height, 16);
      expect(glyphs.advances, hasLength(95));
      int adv(String c) => glyphs.advances[c.codeUnitAt(0) - 32];
      expect(adv(' '), greaterThan(0));
      expect(adv('W'), greaterThan(adv('i')));
      expect(adv('m'), greaterThan(adv('l')));
      // Noto Sans is narrower than Dogica 16 on the words it draws
      expect(adv('e'), lessThan(16));
    });

    test('glyphs of another version, or cut short, are none', () {
      expect(HaloGlyphs.parse(Uint8List.fromList([2, ...bytes.skip(1)])), null);
      expect(HaloGlyphs.parse(bytes.sublist(0, bytes.length - 1)), null);
      expect(HaloGlyphs.parse(Uint8List(3)), null);
    });
  });

  group('a line on Halo', () {
    test('without the glyphs, clean is Large: 11 columns', () {
      expect(HaloText.drawn, HaloFont.large);
      expect(HaloText.line, const LineRoom.columns(11));
      expect(GlassesModel.halo.line(530), const LineRoom.columns(11));
    });

    test('Small: Dogica 8 in the middle of the narrowest row', () {
      HaloText.font = HaloFont.small;
      // the bottom row, 182 + 4: 187 px, 23 characters of 8
      expect(HaloText.line, const LineRoom.columns(23));
    });

    test('Clean: px of the narrowest row, each glyph its advance', () {
      HaloText.glyphs = glyphs;
      final line = HaloText.line;
      expect(line.columns, isFalse);
      expect(line.advances, same(glyphs.advances));
      expect(line.room, GlassesModel.haloChord(182, 16)); // the bottom row
      expect(line.room, 181);
      // more on a line than Large's 11
      expect(line.columnsAbout, greaterThan(11));
      expect(line.width('?'), line.width('\u00e9')); // not ASCII: a '?'
    });

    test('the Assistant wraps to it: each line in the row, none cut', () {
      HaloText.glyphs = glyphs;
      final room = HaloText.line;
      const text =
          'The quick brown fox jumps over the lazy dog, then naps in the '
          'sun for most of the afternoon.';
      final lines = wrapForGlasses(text, room: room).split('\n');
      expect(lines.length, greaterThan(1));
      for (final l in lines) {
        expect(room.width(l), lessThanOrEqualTo(room.room), reason: l);
      }
      expect(lines.join(' '), text);
      // fewer lines than in Large
      expect(
        lines.length,
        lessThan(
          wrapForGlasses(
            text,
            room: const LineRoom.columns(11),
          ).split('\n').length,
        ),
      );
    });
  });

  group('sent to Halo', () {
    test('code first, minified, then the glyphs', () async {
      final code = await rootBundle.loadString(
        'assets/lua/glaz/$haloFontCode.halo.lua',
      );
      final sent = haloFontBytes(code, bytes);
      final n = sent[0] << 8 | sent[1];
      final lua = ascii.decode(sent.sublist(2, 2 + n));
      expect(lua, contains('return function(blob,disp)'));
      expect(lua, isNot(contains('--')));
      expect(sent.sublist(2 + n), bytes);
      expect(sent.length, lessThan(5 * 1024));
    });

    test('pieces under 4 KB, back together whole', () {
      final sent = Uint8List.fromList(List.generate(7000, (i) => i & 0xFF));
      final got = <int>[];
      for (var i = 0; i < 3; i++) {
        final m = haloFontMessage(sent, i);
        expect(m.sublist(0, 4), [0, i, 0, 3]);
        expect(m.length, lessThan(4096));
        got.addAll(m.sublist(4));
      }
      expect(got, sent);
      expect(haloFontMessage(sent, 3), [0, 3, 0, 0]); // past the end
      expect(haloFontMessage(null, 0), [0, 0, 0, 0]); // none
    });

    test('FONT_GET is answered with that piece', () async {
      SharedPreferences.setMockInitialValues({});
      final settings = await Settings.load();
      final link = BytesLink();
      final service = HaloFontService(link, settings);
      await service.load();
      expect(HaloText.glyphs, isNotNull);
      await service.onFetch([fontGet, 0, 1]);
      final (code, m) = link.messages.single;
      expect(code, fontPiece);
      expect(m[1], 1);
      expect(m[3], greaterThanOrEqualTo(2));
      expect(m.length, lessThan(4096));
    });

    test('the font follows the setting', () async {
      SharedPreferences.setMockInitialValues({});
      final settings = await Settings.load();
      final service = HaloFontService(BytesLink(), settings);
      await service.load();
      expect(HaloText.font, HaloFont.clean);
      expect(HaloText.drawn, HaloFont.clean);
      settings.setConfig('glaz', 'font', 'small');
      expect(HaloText.font, HaloFont.small);
      settings.setConfig('glaz', 'font', 'clean_l');
      expect(HaloText.font, HaloFont.cleanL);
      expect(HaloText.glyphs!.height, 18);
      settings.setConfig('glaz', 'font', 'clean_s');
      expect(HaloText.font, HaloFont.cleanS);
      expect(HaloText.glyphs!.height, 13);
      settings.setConfig('glaz', 'font', 'nosuch');
      expect(HaloText.font, HaloFont.clean);
    });

    test('HUD scale shrinks the wrapped line room', () {
      HaloText.glyphs = glyphs;
      final full = HaloText.line.room;
      HaloText.scale = 80;
      expect(HaloText.line.room, lessThan(full));
      expect(
        HaloText.line.room,
        GlassesModel.haloChord(
          GlassesModel.haloScaledRows(80).last,
          16,
          radius: GlassesModel.haloScaledRadius(80),
        ),
      );
    });

    test('calibration Lua is ASCII and applies pan only when asked', () {
      final withPan = haloCalibrationLua(
        panX: 12,
        panY: -8,
        scale: 85,
        showRing: true,
        applyPan: true,
      );
      expect(withPan.codeUnits.every((c) => c < 128), isTrue);
      expect(withPan, contains('set_pan,12,-8'));
      expect(withPan, contains('Size 85%'));
      expect(withPan, contains('d.circle(128,128,102'));

      final noPan = haloCalibrationLua(
        panX: 12,
        panY: -8,
        scale: 85,
        showRing: true,
        applyPan: false,
      );
      expect(noPan, isNot(contains('set_pan')));
      expect(noPan, contains('Size 85%'));
    });
  });
}
