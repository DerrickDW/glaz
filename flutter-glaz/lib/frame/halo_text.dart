import 'dart:math';
import 'dart:typed_data';

import 'font.dart';
import 'model.dart';

/// Halo's text font, picked on the phone (glaz.font; docs/HALO.md,
/// "Fonts"): the font the rows' text is drawn in by glaz/glaz.halo.lua.
enum HaloFont {
  /// Noto Sans 15 px, rasterised by scripts/halo_font.py into glyphs the
  /// phone sends (HaloFontService); [large] until they are there.
  clean,

  /// Dogica 8 px, as Noa draws its answers.
  small,

  /// Dogica 16 px, the font Halo had alone before.
  large;

  /// The font a glaz.font setting names; [clean] for none or an unknown one.
  static HaloFont of(String? name) =>
      values.firstWhere((f) => f.name == name, orElse: () => clean);
}

/// The clean font's glyphs as scripts/halo_font.py lays them out
/// (flutter-glaz/assets/fonts/halo_text.bin): version, height, bits a
/// pixel, first code, count; then per glyph its advance, its data's
/// length and the data.
class HaloGlyphs {
  HaloGlyphs._(this.height, this.advances);

  /// [bytes] read, or null when they are not glyphs this phone knows.
  static HaloGlyphs? parse(Uint8List bytes) {
    // from ' ', at least to '?', which stands in for the rest
    if (bytes.length < 5 || bytes[0] != 1 || bytes[3] != 32) return null;
    final count = bytes[4];
    if (count <= 0x3F - 32) return null;
    final advances = <int>[];
    var at = 5;
    for (var i = 0; i < count; i++) {
      if (at + 2 > bytes.length) return null;
      advances.add(bytes[at]);
      at += 2 + bytes[at + 1];
    }
    if (at != bytes.length) return null;
    return HaloGlyphs._(bytes[1], List.unmodifiable(advances));
  }

  /// The glyphs' height in px.
  final int height;

  /// Each glyph's advance in px, from ' '.
  final List<int> advances;
}

/// The font Halo draws its rows in now, as the phone wraps text for it:
/// [font] from the settings, [glyphs] once loaded (HaloFontService).
class HaloText {
  static HaloFont font = HaloFont.clean;
  static HaloGlyphs? glyphs;

  /// The font Halo draws in: the clean one only with its glyphs.
  static HaloFont get drawn =>
      font == HaloFont.clean && glyphs == null ? HaloFont.large : font;

  /// A line of a module's text on Halo, for the phone to wrap it: the
  /// narrowest of [GlassesModel.haloRows] in the font drawn, since lines
  /// scroll through every row and Halo centres each where it lands. A
  /// font smaller than a row's 16 px sits in its middle (room() in
  /// glaz/glaz.halo.lua).
  static LineRoom get line {
    int narrowest(int h) => GlassesModel.haloRows
        .map(
          (y) =>
              GlassesModel.haloChord(y + (GlassesModel.haloFont - h) ~/ 2, h),
        )
        .reduce(min);
    return switch (drawn) {
      HaloFont.large => const LineRoom.columns(GlassesModel.haloColumns),
      HaloFont.small => LineRoom.columns(narrowest(8) ~/ 8),
      HaloFont.clean => LineRoom.glyphs(
        narrowest(glyphs!.height),
        glyphs!.advances,
      ),
    };
  }
}
