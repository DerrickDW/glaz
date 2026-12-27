import 'dart:math';
import 'dart:typed_data';

import 'font.dart';
import 'model.dart';

/// Halo's text font, picked on the phone (glaz.font; docs/HALO.md,
/// "Fonts"): the font the rows' text is drawn in by glaz/glaz.halo.lua.
enum HaloFont {
  /// Noto Sans 12 px, rasterised by scripts/halo_font.py.
  cleanS('clean_s', 'Clean small', isClean: true),

  /// Noto Sans 15 px, default, rasterised by scripts/halo_font.py.
  clean('clean', 'Clean', isClean: true),

  /// Noto Sans 18 px, rasterised by scripts/halo_font.py.
  cleanL('clean_l', 'Clean large', isClean: true),

  /// Dogica 8 px, as Noa draws its answers.
  small('small', 'Small', isClean: false),

  /// Dogica 16 px, the font Halo had alone before.
  large('large', 'Large', isClean: false);

  const HaloFont(this.key, this.label, {required this.isClean});

  /// The value sent in glaz.font.
  final String key;

  /// Human-readable label shown in Settings and Calibration.
  final String label;

  /// Whether this font is a phone-rasterised Noto Sans bitmap font.
  final bool isClean;

  /// The font a glaz.font setting names; [clean] for none or an unknown one.
  static HaloFont of(String? name) =>
      values.firstWhere((f) => f.key == name, orElse: () => clean);
}

/// The clean font's glyphs as scripts/halo_font.py lays them out
/// (flutter-glaz/assets/fonts/halo_text*.bin): version, height, bits a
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

/// The font and HUD scale Halo draws its rows in now, as the phone wraps
/// text for it: [font] and [scale] from the settings, [glyphs] once loaded
/// (HaloFontService).
class HaloText {
  static HaloFont font = HaloFont.clean;
  static HaloGlyphs? glyphs;
  static int scale = 100;

  /// The font Halo draws in: a clean one only with its glyphs.
  static HaloFont get drawn =>
      font.isClean && glyphs == null ? HaloFont.large : font;

  /// A line of a module's text on Halo, for the phone to wrap it: the
  /// narrowest of Halo's rows at [scale] in the font drawn, since lines
  /// scroll through every row and Halo centres each where it lands. A
  /// font smaller than a row's 16 px sits in its middle (room() in
  /// glaz/glaz.halo.lua).
  static LineRoom get line {
    final r = GlassesModel.haloScaledRadius(scale);
    final rows = GlassesModel.haloScaledRows(scale);
    int narrowest(int h) => rows
        .map(
          (y) => GlassesModel.haloChord(
            y + (GlassesModel.haloFont - h) ~/ 2,
            h,
            radius: r,
          ),
        )
        .reduce(min);
    final d = drawn;
    if (d == HaloFont.large) {
      return LineRoom.columns(max(1, narrowest(GlassesModel.haloFont) ~/ 16));
    }
    if (d == HaloFont.small) {
      return LineRoom.columns(max(1, narrowest(8) ~/ 8));
    }
    return LineRoom.glyphs(narrowest(glyphs!.height), glyphs!.advances);
  }
}
