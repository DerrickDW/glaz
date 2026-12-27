import 'dart:math';

import 'font.dart';
import 'halo_text.dart';

/// Which Brilliant Labs glasses the link holds (docs/HALO.md).
///
/// Frame and Halo share the Lua service (7a230001-...), so the scan in
/// link.dart finds both. Two things tell them apart. Before connecting, the
/// name they advertise: "Frame 4F", "Halo 3C" ([fromName]); a hint, since
/// it may be missing or changed. Once connected, what their Lua service
/// holds: only Halo has the speaker's characteristic ([fromGatt], issue
/// #6). Frame's bootloader advertises "Frame Update" and has no Lua
/// service, so the scan never sees it.
enum GlassesModel {
  frame('Frame'),
  halo('Halo');

  const GlassesModel(this.label);

  /// The product's name, as the glasses advertise it.
  final String label;

  /// The model advertising [name], or null for a name that says nothing:
  /// none yet, or one the user gave the glasses in the phone's Bluetooth
  /// settings.
  static GlassesModel? fromName(String? name) {
    final n = name?.trim() ?? '';
    if (n.startsWith('Halo')) return halo;
    if (n.startsWith('Frame')) return frame;
    return null;
  }

  /// The model whose Lua service holds the characteristics [uuids] (as
  /// their 128-bit strings), or null when there is no Lua service among
  /// them: not discovered yet. Halo's has ...0005, the speaker's audio
  /// from the host, besides Frame's ...0002 and ...0003
  /// (ble_lua.h in halo-firmware).
  static GlassesModel? fromGatt(Iterable<String> uuids) {
    final all = {for (final u in uuids) u.toLowerCase()};
    if (all.contains(haloAudio)) return halo;
    if (all.contains(luaWrite)) return frame;
    return null;
  }

  /// The Lua service's REPL and data, written by the host: Frame's and
  /// Halo's.
  static const luaWrite = '7a230002-5475-a6a4-654c-8431f6ad49c4';

  /// Audio for Halo's speaker, written by the host (HALO_AUDIO_TX_UUID):
  /// Halo's only.
  static const haloAudio = '7a230005-5475-a6a4-654c-8431f6ad49c4';

  /// Whether its require() loads bytecode. Halo's loads text only
  /// (lua_file.c in halo-firmware), so Upload sends it source.
  bool get loadsBytecode => this == frame;

  /// A line of a module's text on these glasses, for the phone to wrap
  /// it before sending: on Frame [framePx] of its font, the module's own
  /// width from where it draws; on Halo the narrowest row in the font it
  /// draws in ([HaloText.line]), whatever the module.
  LineRoom line(int framePx) => switch (this) {
    frame => LineRoom.px(framePx),
    halo => HaloText.line,
  };

  /// Halo's round screen as glaz/glaz.halo.lua lays text out on it: the
  /// circle inside its edge, the size of a row's font, and the tops of the
  /// five rows under the top bar (D.layout: top_y 62, row_h 30).
  static const haloCentre = 128, haloRadius = 118, haloFont = 16;
  static const haloRows = [62, 92, 122, 152, 182];

  /// Usable circle radius on Halo for HUD scale [scalePct] (75..100).
  static int haloScaledRadius(int scalePct) =>
      (haloRadius * scalePct.clamp(75, 100)) ~/ 100;

  /// Row spacing on Halo for HUD scale [scalePct] (75..100), matching
  /// D.settings() in glaz/glaz.halo.lua.
  static int haloScaledRowH(int scalePct) =>
      max(22, (30 * scalePct.clamp(75, 100) / 100).round());

  /// Tops of Halo's five text rows for HUD scale [scalePct] (75..100).
  static List<int> haloScaledRows(int scalePct) {
    final rowH = haloScaledRowH(scalePct);
    final topY = haloCentre - 2 * rowH - 6;
    return [for (var i = 0; i < 5; i++) topY + rowH * i];
  }

  /// chord() in glaz/glaz.halo.lua: how many px of a line whose top is
  /// [y] and [h] px high fit inside the circle of [radius], less 4 px at
  /// either end.
  static int haloChord(int y, int h, {int radius = haloRadius}) {
    final d = max((y - haloCentre).abs(), (y + h - haloCentre).abs());
    if (d >= radius) return 0;
    return max((2 * sqrt(radius * radius - d * d) - 8).floor(), 0);
  }

  /// D.fit in glaz/glaz.halo.lua: how many characters of Dogica [size] px
  /// fit on Halo's line whose top is [y], inside the circle.
  static int haloFit(int y, [int size = haloFont]) =>
      haloChord(y, size) ~/ size;

  /// Characters a line of a module's text holds on Halo in Dogica 16 px
  /// (HaloFont.large): [haloFit] of the narrowest of [haloRows], the top
  /// and bottom ones, since lines scroll through every row and Halo
  /// centres each where it lands. A test keeps it equal to the narrowest
  /// row's.
  static const haloColumns = 11;

  /// The rows of a log the glasses draw for themselves (Assistant's chat,
  /// Factchecker's facts and checks) on screen at once: Frame's four,
  /// Halo's three over its status (apps/assistant/assistant.halo.lua).
  int get logRows => this == halo ? 3 : 4;
}
