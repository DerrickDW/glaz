// Widths of the glasses' font, to cut text into lines that fit their
// screen here, on the phone. The same table as apps/reader/reader.lua (from
// system_font.h in the firmware): per glyph, the byte minus 48 is its
// advance in px, 0 for none; the firmware puts [spacing] between glyphs.

import 'dart:math';

import 'glyphs.dart';

const _ascii =
    '=5=CARD5:;EC8A60B@@?B?A?BA68CCC>OFB@CAABC<>C@GCDBFDADCEGEGA9?:DI;CB=B@?DB5;B8LBBBB;?>ACNDD@<5<A'; // ' ' to '~'
const _latin1 =
    '06>B0F000L0A00M0?D000A06000A000>FGGGGGP@A@AA<;@?FCDDDDDBDCCCCFBCCCCCCCM>A@AA;;@?B@BBBABCBAA@ADBD'; // U+00A0..U+00FF
const _cyrillic =
    'AAH?AA<?>PPHCDECF@B?FAP@DDCDGCDCB@DEHEDALNEG@AMBCCB=F@P@BBCCHABAB=BDIDDAKNEF@@LBAAF=@?5?;MLFCBCC'; // U+0400..U+045F

/// The firmware's gap between glyphs.
const spacing = 4;

/// The font's other Cyrillic (Kazakh, Tatar..): as wide as an 'o'.
const _otherW = 18;

/// The font's emoji: as wide as the widest of them, so a line never overflows.
const _emojiW = 40;

/// Advance of code point [c], gap included; 0 for none.
int glyphWidth(int c) {
  String t;
  int base;
  if (c >= 32 && c <= 126) {
    t = _ascii;
    base = 32;
  } else if (c >= 0xA0 && c <= 0xFF) {
    t = _latin1;
    base = 0xA0;
  } else if (c >= 0x400 && c <= 0x45F) {
    t = _cyrillic;
    base = 0x400;
  } else if (c >= 0x490 && c <= 0x4FF) {
    return _otherW + spacing;
  } else if (isFontEmoji(c)) {
    return _emojiW + spacing;
  } else {
    return 0;
  }
  final w = t.codeUnitAt(c - base) - 48;
  return w > 0 ? w + spacing : 0;
}

/// How wide [s] is drawn, in px.
int textWidth(String s) => LineRoom.px(0).width(s);

/// [s] cut to at most [px] wide; ending in '..' when [mark] and it was cut.
String cutToWidth(String s, int px, {bool mark = true}) =>
    LineRoom.px(px).cut(s, mark: mark);

/// [text] in lines at most [px] wide, broken between words; a word wider
/// than a line is cut. The lines after the first start with [indent].
List<String> wrapToWidth(String text, int px, {String indent = ''}) =>
    LineRoom.px(px).wrap(text, indent: indent);

/// What a line on the glasses holds: [room] px of Frame's font, whose
/// glyphs are as wide as the table above says, or [room] characters of a
/// font as wide for every one, Halo's Dogica, or [room] px of Halo's
/// clean font, its glyphs as wide as [advances] says (GlassesModel.line
/// in model.dart).
class LineRoom {
  const LineRoom.px(this.room) : columns = false, advances = null;

  /// Halo's Dogica draws what it lacks as one '?' a character
  /// (glaz/glaz.halo.lua), so every character takes one column.
  const LineRoom.columns(this.room) : columns = true, advances = null;

  /// Halo's clean font (frame/halo_text.dart): [advances] of printable
  /// ASCII from ' ', in px; anything else is drawn as a '?'.
  const LineRoom.glyphs(this.room, List<int> this.advances) : columns = false;

  const LineRoom._(this.room, this.columns, this.advances);

  final int room;
  final bool columns;
  final List<int>? advances;

  @override
  bool operator ==(Object other) =>
      other is LineRoom &&
      other.room == room &&
      other.columns == columns &&
      identical(other.advances, advances);

  @override
  int get hashCode => Object.hash(room, columns, advances);

  int _glyph(int c) {
    if (columns) return 1;
    final a = advances;
    if (a == null) return glyphWidth(c);
    return a[(c >= 32 && c < 32 + a.length ? c : 0x3F) - 32];
  }

  /// About how many characters of text a line holds: [room] itself in
  /// columns, else [room] over the width of a common word's letters.
  int get columnsAbout {
    if (columns) return room;
    const sample = 'the line of text';
    return max(1, room * sample.length ~/ width(sample));
  }

  /// How much of a line [s] takes: px, or characters.
  int width(String s) {
    var w = 0;
    for (final c in s.runes) {
      w += _glyph(c);
    }
    return w;
  }

  /// What is left of the line after [lead], drawn before the text.
  LineRoom after(String lead) =>
      LineRoom._(room - width(lead), columns, advances);

  /// [s] cut to the line; ending in '..' when [mark] and it was cut.
  String cut(String s, {bool mark = true}) {
    if (width(s) <= room) return s;
    final left = mark ? room - width('..') : room;
    final out = StringBuffer();
    var w = 0;
    for (final c in s.runes) {
      final g = _glyph(c);
      if (w + g > left) break;
      out.writeCharCode(c);
      w += g;
    }
    return mark ? '${out.toString().trimRight()}..' : out.toString();
  }

  /// [text] in lines that fit, broken between words; a word longer than a
  /// line is cut. The lines after the first start with [indent].
  List<String> wrap(String text, {String indent = ''}) {
    final lines = <String>[];
    var line = '';
    for (var word in text.split(RegExp(r'\s+'))) {
      if (word.isEmpty) continue;
      final lead = lines.isEmpty ? '' : indent;
      final joined = line.isEmpty ? '$lead$word' : '$line $word';
      if (width(joined) <= room) {
        line = joined;
        continue;
      }
      if (line.isNotEmpty) {
        lines.add(line);
        line = '';
      }
      // a word too wide for a line of its own: cut into pieces that fit,
      // a character at least, so a line too narrow for one still ends
      while (width('$indent$word') > room) {
        var head = cut('$indent$word', mark: false);
        if (head.length <= indent.length) {
          head = '$indent${String.fromCharCode(word.runes.first)}';
        }
        lines.add(head);
        word = word.substring(head.length - indent.length);
        if (word.isEmpty) break;
      }
      if (word.isEmpty) continue;
      line = lines.isEmpty ? word : '$indent$word';
    }
    if (line.isNotEmpty) lines.add(line);
    return lines;
  }
}
