import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../frame/halo_text.dart';
import '../frame/link.dart';
import '../frame/lua_min.dart';
import '../frame/protocol.dart';
import '../frame/upload.dart';
import '../settings.dart';
import 'glaz_log.dart';

/// Where Halo's clean font is, as scripts/halo_font.py writes it.
const haloFontAsset = 'assets/fonts/halo_text.bin';

/// The most of the font one piece carries: with its header, under Halo's
/// 4 KB receive buffer, as an app's pieces (app_stream.dart).
const haloFontPiece = 3 * 1024;

/// What Halo is sent of its clean font, all its pieces one after another:
/// '>s2' the code that draws it, minified, then the glyphs.
Uint8List haloFontBytes(String code, Uint8List glyphs) {
  final c = ascii.encode(minifyLua(code));
  return Uint8List.fromList([c.length >> 8, c.length & 0xFF, ...c, ...glyphs]);
}

/// The FONT message with piece [i] of [bytes]: '>HH' piece and the count
/// of pieces, then the piece. [bytes] null, or [i] past the end: a count
/// of 0, the phone has no font.
List<int> haloFontMessage(Uint8List? bytes, int i) {
  final n = bytes == null
      ? 0
      : max(1, (bytes.length + haloFontPiece - 1) ~/ haloFontPiece);
  final count = i < n ? n : 0;
  final from = i * haloFontPiece;
  return [
    i >> 8 & 0xFF,
    i & 0xFF,
    count >> 8,
    count & 0xFF,
    if (count > 0)
      ...bytes!.sublist(from, min(from + haloFontPiece, bytes.length)),
  ];
}

/// Halo's clean font (docs/HALO.md, "Fonts"): its code
/// (glaz/glaz_font.halo.lua) and glyphs, which the phone keeps and sends
/// when Halo asks for them, piece by piece (FONT_GET), while glaz.font is
/// 'clean'; and the font Halo draws in, kept in [HaloText] for the
/// services that wrap text for it.
class HaloFontService {
  HaloFontService(this.link, this.settings, {AssetBundle? bundle})
    : _bundle = bundle ?? rootBundle;

  final FrameLink link;
  final Settings settings;
  final AssetBundle _bundle;

  /// What Halo is sent ([haloFontBytes]); null with no font to send.
  Uint8List? _bytes;

  Future<void> load() async {
    try {
      final glyphs = (await _bundle.load(haloFontAsset)).buffer.asUint8List();
      final code = await _bundle.loadString(
        'assets/lua/glaz/$haloFontCode.halo.lua',
      );
      HaloText.glyphs = HaloGlyphs.parse(glyphs);
      _bytes = HaloText.glyphs == null ? null : haloFontBytes(code, glyphs);
    } catch (_) {
      HaloText.glyphs = _bytes = null; // drawn in Dogica, then
    }
    _sync();
    settings.addListener(_sync);
  }

  void _sync() => HaloText.font = HaloFont.of(settings.config('glaz', 'font'));

  void attach() {
    link.events.listen((m) {
      if (m.isNotEmpty && m[0] == fontGet) onFetch(m);
    });
  }

  /// [0x35, piece (2)]: answered with that piece.
  @visibleForTesting
  Future<void> onFetch(List<int> m) async {
    if (m.length < 3) return;
    final i = m[1] << 8 | m[2];
    final bytes = _bytes;
    if (i == 0) {
      glazLog(
        LogKind.message,
        bytes == null
            ? 'FONT_GET: no font'
            : 'FONT_GET: ${bytes.length} B of font',
        problem: bytes == null,
      );
    }
    await link.send(fontPiece, haloFontMessage(bytes, i), log: false);
  }
}
