import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';

import '../frame/halo_text.dart';
import '../frame/model.dart';
import '../frame/protocol.dart';
import '../services/services.dart';
import '../settings.dart';
import '../theme.dart';

/// Builds the ASCII-only Lua snippet sent over LUA_EVAL to draw the live
/// calibration target on Halo's 256x256 round display. Costs 0 bytes of
/// Halo flash.
String haloCalibrationLua({
  required int panX,
  required int panY,
  required int scale,
  required bool showRing,
  int accentRgb = 0x31A2F2,
  bool applyPan = true,
}) {
  final sc = scale.clamp(Settings.minHudScale, Settings.maxHudScale);
  final px = panX.clamp(-Settings.maxPan, Settings.maxPan);
  final py = panY.clamp(-Settings.maxPan, Settings.maxPan);
  final r = GlassesModel.haloScaledRadius(sc);
  final edge = r + 2;
  final rowH = GlassesModel.haloScaledRowH(sc);
  final topY = 128 - 2 * rowH - 6;
  final statusY = 128 - ((128 - 26) * sc) ~/ 100;
  final crumbY = 128 - ((128 - 42) * sc) ~/ 100;
  final iconY = 128 + ((206 - 128) * sc) ~/ 100;
  final ringHex = (accentRgb & 0xFFFFFF).toRadixString(16).padLeft(6, '0');
  final innerRing = showRing ? 'd.circle(128,128,$r,0x444444,false)' : '';
  // set_pan writes /lfs/settings NVS and VGA020 I2C registers: only include
  // it when the offset actually changed, never on Size/Font/Ring redraws.
  final setPan = applyPan ? 'pcall(d.set_pan,$px,$py) ' : '';
  return 'local d=frame.display '
      'pcall(d.power_save,false) '
      '$setPan'
      'd.clear() '
      'd.circle(128,128,$edge,0x$ringHex,false) '
      '$innerRing '
      'd.line(128,${128 - edge},128,${128 - edge + 10},0xF7E26B) '
      'd.line(128,${128 + edge - 10},128,${128 + edge},0xF7E26B) '
      'd.line(${128 - edge},128,${128 - edge + 10},128,0xF7E26B) '
      'd.line(${128 + edge - 10},128,${128 + edge},128,0xF7E26B) '
      'd.line(120,128,136,128,0x555555) '
      'd.line(128,120,128,136,0x555555) '
      'd.set_font(0,8,1) '
      'd.text("12:34  85%",89,$statusY,0x9D9D9D) '
      'd.text("Calibrate",93,$crumbY,0x$ringHex) '
      'd.rect(104,$iconY,16,16,0x666666,false) '
      'd.rect(136,$iconY,16,16,0x666666,false) '
      'local t=glaz_screen and glaz_screen.text '
      'if t then '
      't("X:$px Y:$py",0,${topY + rowH},"WHITE") '
      't("Size $sc%",0,${topY + 2 * rowH},0x$ringHex) '
      't("<--- edges --->",0,${topY + 3 * rowH},"GREY") '
      'else d.set_font(0,16,1) '
      'd.text("X:$px Y:$py",64,${topY + rowH},0xFFFFFF) '
      'd.text("Size $sc%",64,${topY + 2 * rowH},0x$ringHex) end';
}

const _accentHex = <String, int>{
  'SKYBLUE': 0x31A2F2,
  'CLOUDBLUE': 0xB2DCEF,
  'LIGHTGREEN': 0xA3CE27,
  'GREEN': 0x44891A,
  'YELLOW': 0xF7E26B,
  'ORANGE': 0xEB8931,
  'PINK': 0xE06F8B,
  'RED': 0xBE2633,
  'WHITE': 0xFFFFFF,
};

/// Live phone-driven HUD calibration for Halo: lets the wearer drag or
/// nudge the picture offset (set_pan), adjust HUD bounds scale (glaz.scale),
/// and pick the text font (glaz.font) while watching a live bounds target
/// drawn directly on the glasses via LUA_EVAL (0 bytes of Halo flash).
class DisplayCalibrateScreen extends StatefulWidget {
  const DisplayCalibrateScreen({super.key});

  @override
  State<DisplayCalibrateScreen> createState() => _DisplayCalibrateScreenState();
}

class _DisplayCalibrateScreenState extends State<DisplayCalibrateScreen> {
  static const _drawThrottle = Duration(milliseconds: 220);
  // Match Noa's 600 ms debounce for set_pan so rapid nudges never hammer
  // Halo's /lfs/settings NVS or VGA020 pan registers.
  static const _panDebounce = Duration(milliseconds: 600);
  static const _fontReloadDelay = Duration(milliseconds: 900);

  Timer? _sendTimer;
  Timer? _fontTimer;
  bool _sending = false;
  bool _dirty = false;
  bool _hidMenu = false;
  int? _sentPanX;
  int? _sentPanY;
  // Live drag preview offset (committed to Settings & Halo on release).
  int? _dragPanX;
  int? _dragPanY;
  String? _error;

  Services get _services => Services.instance;
  Settings get _settings => _services.settings;
  bool get _haloLive =>
      _services.link.connected && _services.link.model == GlassesModel.halo;

  int get _displayPanX => _dragPanX ?? _settings.panX;
  int get _displayPanY => _dragPanY ?? _settings.panY;

  int get _accentRgb =>
      _accentHex[_settings.config('glaz', 'accent') ?? 'SKYBLUE'] ?? 0x31A2F2;
  bool get _ringOn => (_settings.config('glaz', 'ring') ?? 'off') == 'on';
  HaloFont get _font => HaloFont.of(_settings.config('glaz', 'font'));

  @override
  void initState() {
    super.initState();
    _sentPanX = _settings.panX;
    _sentPanY = _settings.panY;
    _settings.addListener(_onSettingsChanged);
    _services.link.addListener(_onLinkChanged);
    if (_haloLive) {
      _startOnGlasses();
    }
  }

  @override
  void dispose() {
    _sendTimer?.cancel();
    _fontTimer?.cancel();
    _settings.removeListener(_onSettingsChanged);
    _services.link.removeListener(_onLinkChanged);
    if (_hidMenu && _haloLive) {
      unawaited(_services.link.send(menuShow, const []));
    }
    super.dispose();
  }

  void _onSettingsChanged() {
    if (mounted) setState(() {});
  }

  void _onLinkChanged() {
    if (!mounted) return;
    setState(() {});
    if (_haloLive && !_hidMenu) {
      _startOnGlasses();
    }
  }

  Future<void> _startOnGlasses() async {
    _hidMenu = true;
    try {
      await _services.link.send(menuHide, const []);
    } catch (_) {}
    _scheduleDraw(immediate: true);
  }

  void _scheduleDraw({bool immediate = false, bool panChanged = false}) {
    if (!_haloLive) return;
    _dirty = true;
    if (immediate) {
      _sendTimer?.cancel();
      _sendTimer = null;
      _flushDraw();
      return;
    }
    if (panChanged) {
      // Debounce pan changes by 600 ms (reset timer on each nudge).
      _sendTimer?.cancel();
      _sendTimer = Timer(_panDebounce, () {
        _sendTimer = null;
        _flushDraw();
      });
      return;
    }
    _sendTimer ??= Timer(_drawThrottle, () {
      _sendTimer = null;
      _flushDraw();
    });
  }

  Future<void> _flushDraw() async {
    if (_sending || !_dirty || !_haloLive) return;
    _sending = true;
    _dirty = false;
    final px = _settings.panX;
    final py = _settings.panY;
    final panChanged = px != _sentPanX || py != _sentPanY;
    final lua = haloCalibrationLua(
      panX: px,
      panY: py,
      scale: _settings.hudScale,
      showRing: _ringOn,
      accentRgb: _accentRgb,
      applyPan: panChanged,
    );
    try {
      final ans = await _services.lua.run(lua);
      if (ans.ok && panChanged) {
        _sentPanX = px;
        _sentPanY = py;
      }
      if (mounted) {
        setState(() => _error = ans.ok ? null : ans.text);
      }
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      _sending = false;
      if (_dirty && mounted) _scheduleDraw();
    }
  }

  void _nudge(int dx, int dy) {
    _settings
      ..panX = _settings.panX + dx
      ..panY = _settings.panY + dy;
    _scheduleDraw(panChanged: true);
  }

  void _setFont(HaloFont font) {
    _settings.setConfig('glaz', 'font', font.key);
    _scheduleDraw();
    // SettingsSync debounces 600 ms and Halo fetches clean fonts over BLE:
    // redraw once more so the sample rows reflect the newly loaded font.
    _fontTimer?.cancel();
    _fontTimer = Timer(_fontReloadDelay, () {
      if (mounted) _scheduleDraw(immediate: true);
    });
  }

  void _setRing(bool on) {
    _settings.setConfig('glaz', 'ring', on ? 'on' : 'off');
    _scheduleDraw();
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final mono = text.bodyMedium?.copyWith(fontFamily: monoFamily);
    final accent = Color(0xFF000000 | _accentRgb);
    final panX = _displayPanX;
    final panY = _displayPanY;
    final scale = _settings.hudScale;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Calibrate HUD'),
        actions: [
          if (_haloLive)
            IconButton(
              tooltip: 'Redraw on glasses',
              icon: const Icon(Icons.refresh),
              onPressed: _startOnGlasses,
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          _StatusBanner(
            connected: _services.link.connected,
            model: _services.link.model,
            error: _error,
          ),
          const SizedBox(height: 12),
          Center(
            child: Column(
              children: [
                GestureDetector(
                  onPanStart: (_) {
                    _dragPanX = _settings.panX;
                    _dragPanY = _settings.panY;
                  },
                  onPanUpdate: (d) {
                    // 220 px preview represents 256 px panel; update locally
                    // and send one set_pan to Halo on release.
                    final dx = (d.delta.dx * 256 / 220).round();
                    final dy = (d.delta.dy * 256 / 220).round();
                    if (dx != 0 || dy != 0) {
                      setState(() {
                        _dragPanX = ((_dragPanX ?? _settings.panX) + dx).clamp(
                          -Settings.maxPan,
                          Settings.maxPan,
                        );
                        _dragPanY = ((_dragPanY ?? _settings.panY) + dy).clamp(
                          -Settings.maxPan,
                          Settings.maxPan,
                        );
                      });
                    }
                  },
                  onPanEnd: (_) {
                    final x = _dragPanX;
                    final y = _dragPanY;
                    _dragPanX = null;
                    _dragPanY = null;
                    if (x != null && y != null) {
                      _settings
                        ..panX = x
                        ..panY = y;
                      _scheduleDraw(immediate: true);
                    }
                  },
                  onPanCancel: () {
                    setState(() {
                      _dragPanX = null;
                      _dragPanY = null;
                    });
                  },
                  child: Container(
                    width: 220,
                    height: 220,
                    decoration: BoxDecoration(
                      color: Colors.black,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: Colors.white24),
                    ),
                    child: CustomPaint(
                      painter: _HudPreviewPainter(
                        panX: panX,
                        panY: panY,
                        scale: scale,
                        accent: accent,
                        fontLabel: _font.label,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Drag the target or nudge below  |  X: $panX  Y: $panY  Size: $scale%',
                  style: mono?.copyWith(color: FrameColors.grey),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Position (offset)', style: text.titleSmall),
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      IconButton.filledTonal(
                        tooltip: 'Left',
                        onPressed: () => _nudge(-2, 0),
                        icon: const Icon(Icons.arrow_back),
                      ),
                      Column(
                        children: [
                          IconButton.filledTonal(
                            tooltip: 'Up',
                            onPressed: () => _nudge(0, -2),
                            icon: const Icon(Icons.arrow_upward),
                          ),
                          const SizedBox(height: 4),
                          OutlinedButton(
                            onPressed: panX == 0 && panY == 0
                                ? null
                                : () {
                                    _settings
                                      ..panX = 0
                                      ..panY = 0;
                                    _scheduleDraw(immediate: true);
                                  },
                            child: const Text('Centre'),
                          ),
                          const SizedBox(height: 4),
                          IconButton.filledTonal(
                            tooltip: 'Down',
                            onPressed: () => _nudge(0, 2),
                            icon: const Icon(Icons.arrow_downward),
                          ),
                        ],
                      ),
                      IconButton.filledTonal(
                        tooltip: 'Right',
                        onPressed: () => _nudge(2, 0),
                        icon: const Icon(Icons.arrow_forward),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'HUD size (bounds)',
                          style: text.titleSmall,
                        ),
                      ),
                      Text('$scale%', style: mono),
                      TextButton(
                        onPressed: scale == Settings.maxHudScale
                            ? null
                            : () {
                                _settings.hudScale = Settings.maxHudScale;
                                _scheduleDraw(immediate: true);
                              },
                        child: const Text('100%'),
                      ),
                    ],
                  ),
                  Slider(
                    min: Settings.minHudScale.toDouble(),
                    max: Settings.maxHudScale.toDouble(),
                    divisions: Settings.maxHudScale - Settings.minHudScale,
                    value: scale.toDouble(),
                    label: '$scale%',
                    onChanged: (v) {
                      _settings.hudScale = v.round();
                      _scheduleDraw();
                    },
                  ),
                  Text(
                    'Pulls the circle, top bar and text rows inward if the '
                    'edges clip in your view.',
                    style: text.bodySmall?.copyWith(color: FrameColors.grey),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Text font', style: text.titleSmall),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final f in HaloFont.values)
                        ChoiceChip(
                          label: Text(f.label),
                          selected: _font == f,
                          onSelected: (_) => _setFont(f),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Edge ring'),
                    subtitle: const Text(
                      'Keep a thin ring round the calibrated circle.',
                    ),
                    value: _ringOn,
                    onChanged: _setRing,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StatusBanner extends StatelessWidget {
  const _StatusBanner({
    required this.connected,
    required this.model,
    required this.error,
  });

  final bool connected;
  final GlassesModel model;
  final String? error;

  @override
  Widget build(BuildContext context) {
    final (Color color, IconData icon, String msg) = error != null
        ? (FrameColors.red, Icons.error_outline, error!)
        : !connected
        ? (
            FrameColors.grey,
            Icons.bluetooth_disabled,
            'Connect Halo to preview the calibration target live on the glasses.',
          )
        : model != GlassesModel.halo
        ? (
            FrameColors.yellow,
            Icons.info_outline,
            'Connected to Frame. Offset and HUD size apply to Halo only.',
          )
        : (
            FrameColors.lightGreen,
            Icons.visibility,
            'Live on Halo. Adjust until the yellow edge ticks sit comfortably in view.',
          );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: color.withAlpha(28),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withAlpha(90)),
      ),
      child: Row(
        children: [
          Icon(icon, color: color, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Text(msg, style: Theme.of(context).textTheme.bodySmall),
          ),
        ],
      ),
    );
  }
}

class _HudPreviewPainter extends CustomPainter {
  _HudPreviewPainter({
    required this.panX,
    required this.panY,
    required this.scale,
    required this.accent,
    required this.fontLabel,
  });

  final int panX;
  final int panY;
  final int scale;
  final Color accent;
  final String fontLabel;

  @override
  void paint(Canvas canvas, Size size) {
    final k = size.width / 256.0;
    final cx = (128 + panX) * k;
    final cy = (128 + panY) * k;
    final r = GlassesModel.haloScaledRadius(scale) * k;
    final edge = (GlassesModel.haloScaledRadius(scale) + 2) * k;

    // Panel clip
    canvas.save();
    canvas.clipRRect(
      RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(16)),
    );

    // Outer 256x256 guide circle (unpanned)
    canvas.drawCircle(
      Offset(128 * k, 128 * k),
      120 * k,
      Paint()
        ..color = Colors.white12
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );

    // Calibrated circle
    canvas.drawCircle(
      Offset(cx, cy),
      edge,
      Paint()
        ..color = accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6,
    );

    // Edge ticks (N/S/E/W)
    final tick = Paint()
      ..color = FrameColors.yellow
      ..strokeWidth = 2;
    final t = 10 * k;
    canvas.drawLine(Offset(cx, cy - edge), Offset(cx, cy - edge + t), tick);
    canvas.drawLine(Offset(cx, cy + edge - t), Offset(cx, cy + edge), tick);
    canvas.drawLine(Offset(cx - edge, cy), Offset(cx - edge + t, cy), tick);
    canvas.drawLine(Offset(cx + edge - t, cy), Offset(cx + edge, cy), tick);

    // Crosshair
    final cross = Paint()
      ..color = Colors.white30
      ..strokeWidth = 1;
    canvas.drawLine(Offset(cx - 8 * k, cy), Offset(cx + 8 * k, cy), cross);
    canvas.drawLine(Offset(cx, cy - 8 * k), Offset(cx, cy + 8 * k), cross);

    // Five text-row bands inside the calibrated circle
    final rowPaint = Paint()
      ..color = Colors.white24
      ..strokeWidth = 1;
    for (final y in GlassesModel.haloScaledRows(scale)) {
      final chord = GlassesModel.haloChord(
        y,
        16,
        radius: GlassesModel.haloScaledRadius(scale),
      );
      if (chord <= 0) continue;
      final py = (y + 8 + panY) * k;
      final half = min(chord * k / 2, r);
      canvas.drawLine(Offset(cx - half, py), Offset(cx + half, py), rowPaint);
    }

    // Center label
    final tp = TextPainter(
      text: TextSpan(
        text: '$scale%\n$fontLabel',
        style: TextStyle(
          color: Colors.white70,
          fontSize: 11,
          fontFamily: monoFamily,
        ),
      ),
      textAlign: TextAlign.center,
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, Offset(cx - tp.width / 2, cy - tp.height / 2));

    canvas.restore();
  }

  @override
  bool shouldRepaint(_HudPreviewPainter old) =>
      old.panX != panX ||
      old.panY != panY ||
      old.scale != scale ||
      old.accent != accent ||
      old.fontLabel != fontLabel;
}
