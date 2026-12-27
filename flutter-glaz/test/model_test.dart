import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';

import 'package:glaz/frame/font.dart';
import 'package:glaz/frame/model.dart';

void main() {
  test('the advertised name tells Frame from Halo', () {
    expect(GlassesModel.fromName('Frame 4F'), GlassesModel.frame);
    expect(GlassesModel.fromName('Halo 3C'), GlassesModel.halo);
    expect(GlassesModel.fromName(' Halo 3C'), GlassesModel.halo);
  });

  test('a name that says neither gives no model', () {
    expect(GlassesModel.fromName(null), isNull);
    expect(GlassesModel.fromName(''), isNull);
    expect(GlassesModel.fromName('My glasses'), isNull);
  });

  test('once connected, the Lua service tells Frame from Halo', () {
    const lua = '7a230001-5475-a6a4-654c-8431f6ad49c4';
    final frame = [
      lua,
      GlassesModel.luaWrite,
      '7a230003-5475-a6a4-654c-8431f6ad49c4',
    ];
    expect(GlassesModel.fromGatt(frame), GlassesModel.frame);
    expect(
      GlassesModel.fromGatt([...frame, GlassesModel.haloAudio.toUpperCase()]),
      GlassesModel.halo,
    );
    // not discovered yet, or no Lua service: no word
    expect(GlassesModel.fromGatt([]), isNull);
    expect(
      GlassesModel.fromGatt(['00002a19-0000-1000-8000-00805f9b34fb']),
      isNull,
    );
  });

  test('only Frame loads bytecode', () {
    expect(GlassesModel.frame.loadsBytecode, isTrue);
    expect(GlassesModel.halo.loadsBytecode, isFalse);
  });

  group('a line per model', () {
    test('Frame: px of its font; Halo: characters, whatever the app', () {
      expect(GlassesModel.frame.line(530), const LineRoom.px(530));
      expect(GlassesModel.frame.line(560), const LineRoom.px(560));
      expect(GlassesModel.halo.line(530), const LineRoom.columns(11));
      expect(GlassesModel.halo.line(560), GlassesModel.halo.line(530));
    });

    test("Halo's columns: D.fit of its narrowest row", () async {
      // glaz.halo.lua itself, in Lua 5.4: its rows and what each holds
      final r = await Process.run('lua', [
        '-e',
        '''
frame = { display = {} }
local D = dofile('../glaz/glaz.halo.lua')
local L = D.layout
for i = 0, L.visible_rows - 1 do
  local y = L.top_y + L.row_h * i
  print(y, D.fit(y, 16))
end
print(L.notice_chars)
''',
      ]);
      expect(r.stderr, isEmpty);
      final out = (r.stdout as String).trim().split('\n');
      final rows = [
        for (final l in out.take(out.length - 1)) l.split('\t').map(int.parse),
      ];
      expect([for (final r in rows) r.first], GlassesModel.haloRows);
      for (final [y, fit] in rows.map((r) => r.toList())) {
        expect(GlassesModel.haloFit(y), fit, reason: 'row at $y');
      }
      final narrowest = GlassesModel.haloRows
          .map(GlassesModel.haloFit)
          .reduce(min);
      expect(GlassesModel.haloColumns, narrowest);
      expect(GlassesModel.haloColumns, int.parse(out.last)); // notice_chars
      // the rest of the circle as D.fit has it
      expect(GlassesModel.haloFit(250), 0);
      expect(GlassesModel.haloFit(26, 8), greaterThan(0));
    });
  });

  group('LineRoom', () {
    const halo = LineRoom.columns(11);

    test('Halo wraps at 11 characters, words whole', () {
      // 'danger pinch point c' was cut on the glasses at Frame's width
      const text = 'Danger: pinch point, keep clear of the rollers';
      final lines = halo.wrap(text);
      expect(lines, [
        'Danger:',
        'pinch',
        'point, keep',
        'clear of',
        'the rollers',
      ]);
      expect(lines.join(' '), text);
      for (final l in lines) {
        expect(l.length, lessThanOrEqualTo(11));
      }
    });

    test('every character a column: Halo draws each it lacks as one ?', () {
      expect(halo.width('Привет мир'), 10);
      expect(halo.width('a\u{1F600}b'), 3);
      expect(halo.wrap('Привет мир, как дела'), ['Привет мир,', 'как дела']);
    });

    test('a word longer than a line is cut into lines that fit', () {
      final lines = halo.wrap('x' * 30);
      expect(lines, ['x' * 11, 'x' * 11, 'x' * 8]);
      expect(halo.wrap('- ${'y' * 12}', indent: '  '), [
        '-',
        '  ${'y' * 9}',
        '  yyy',
      ]);
    });

    test('cut to the line, .. when cut; what a lead leaves', () {
      expect(halo.cut('Telegram: Message 60'), 'Telegram:..');
      expect(halo.cut('short'), 'short');
      expect(halo.after('> ').room, 9);
      expect(halo.after('> ').cut('Telegram: Message 60'), 'Telegra..');
      expect(const LineRoom.px(560).after('> ').room, 560 - textWidth('> '));
    });

    test('a line too narrow for a character still ends', () {
      expect(const LineRoom.columns(0).wrap('ab c'), ['a', 'b', 'c']);
      expect(const LineRoom.px(2).wrap('ab'), ['a', 'b']);
    });

    test("Frame's as before: px of its font", () {
      const frame = LineRoom.px(300);
      expect(frame.width('Привет'), textWidth('Привет'));
      expect(
        frame.wrap('Привет мир ' * 20),
        wrapToWidth('Привет мир ' * 20, 300),
      );
    });
  });
}
