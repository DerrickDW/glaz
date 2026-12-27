import 'package:flutter/material.dart';

import '../glasses_menu.dart';
import '../services/services.dart';
import '../settings.dart';
import '../theme.dart';
import 'display_calibrate_screen.dart';
import 'module_settings_screen.dart';

/// The accent's options as Halo draws them (RGB in glaz/glaz.halo.lua).
const _accentColors = {
  'SKYBLUE': Color(0xFF31A2F2),
  'CLOUDBLUE': Color(0xFFB2DCEF),
  'LIGHTGREEN': Color(0xFFA3CE27),
  'GREEN': Color(0xFF44891A),
  'YELLOW': Color(0xFFF7E26B),
  'ORANGE': Color(0xFFEB8931),
  'PINK': Color(0xFFE06F8B),
  'RED': Color(0xFFBE2633),
  'WHITE': Color(0xFFFFFFFF),
};

/// The app's own settings, the ones no module or service owns.
class AppSettingsScreen extends StatelessWidget {
  const AppSettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final settings = Services.instance.settings;
    final text = Theme.of(context).textTheme;
    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) => ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
            child: Text('Remote', style: text.titleMedium),
          ),
          Card(
            clipBehavior: Clip.antiAlias,
            child: SwitchListTile(
              secondary: const Icon(
                Icons.do_not_touch_outlined,
                color: FrameColors.skyBlue,
              ),
              title: const Text('Glasses gestures off'),
              subtitle: const Text(
                'While the Remote tab is open, the glasses ignore tilts and '
                'taps on the arm, except a triple tap to sleep and one or '
                'two taps on a blank screen. While a keyboard remote is '
                'connected, all but the triple tap.',
              ),
              value: settings.remoteHandsOff,
              onChanged: (on) => settings.remoteHandsOff = on,
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 24, 4, 8),
            child: Text('Halo\'s screen', style: text.titleMedium),
          ),
          Card(
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                for (final s in glazSettings)
                  ChoiceSetting(
                    'glaz',
                    s,
                    swatches: s.key == 'accent' ? _accentColors : null,
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 12, 4, 0),
            child: Text(
              'Sent to the glasses as you change them; the next screen they '
              'draw has them. Frame keeps its colours and font.',
              style: text.bodySmall?.copyWith(color: FrameColors.grey),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 24, 4, 8),
            child: Text('Display', style: text.titleMedium),
          ),
          Card(
            clipBehavior: Clip.antiAlias,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const ListTile(
                  leading: Icon(Icons.open_with, color: FrameColors.skyBlue),
                  title: Text('Picture offset'),
                  subtitle: Text(
                    'Moves the picture on Halo\'s screen until it sits in '
                    'the middle of your eye\'s view. Frame has no offset.',
                  ),
                ),
                _PanSlider(
                  label: 'X',
                  value: settings.panX,
                  onChanged: (v) => settings.panX = v,
                ),
                _PanSlider(
                  label: 'Y',
                  value: settings.panY,
                  onChanged: (v) => settings.panY = v,
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 44,
                        child: Text(
                          'Size',
                          style: text.bodyMedium?.copyWith(
                            fontFamily: monoFamily,
                          ),
                        ),
                      ),
                      Expanded(
                        child: Slider(
                          min: Settings.minHudScale.toDouble(),
                          max: Settings.maxHudScale.toDouble(),
                          divisions:
                              Settings.maxHudScale - Settings.minHudScale,
                          value: settings.hudScale.toDouble(),
                          label: '${settings.hudScale}%',
                          onChanged: (v) => settings.hudScale = v.round(),
                        ),
                      ),
                      SizedBox(
                        width: 44,
                        child: Text(
                          '${settings.hudScale}%',
                          textAlign: TextAlign.end,
                          style: text.bodyMedium?.copyWith(
                            fontFamily: monoFamily,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 8, 8),
                  child: Row(
                    children: [
                      Flexible(
                        child: FilledButton.tonalIcon(
                          onPressed: () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => const DisplayCalibrateScreen(),
                            ),
                          ),
                          icon: const Icon(Icons.tune, size: 18),
                          label: const Text('Calibrate'),
                        ),
                      ),
                      const Spacer(),
                      TextButton(
                        onPressed:
                            settings.panX == 0 &&
                                settings.panY == 0 &&
                                settings.hudScale == Settings.maxHudScale
                            ? null
                            : () => settings
                                ..panX = 0
                                ..panY = 0
                                ..hudScale = Settings.maxHudScale,
                        child: const Text('Centre'),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 24, 4, 8),
            child: Text('Clock', style: text.titleMedium),
          ),
          Card(
            clipBehavior: Clip.antiAlias,
            child: ListTile(
              title: const Text('Clock on the glasses'),
              subtitle: const Text(
                'The top bar, Halo\'s clock of a press, and the times in '
                'notifications and Translate. 12 h shows 9:05, and PM '
                'under the time on Halo\'s press.',
              ),
              trailing: DropdownButton<String>(
                value: settings.clockFormat,
                underline: const SizedBox.shrink(),
                items: [
                  for (final f in Settings.clockFormats)
                    DropdownMenuItem(
                      value: f,
                      child: Text(switch (f) {
                        '12' => '12 h',
                        '24' => '24 h',
                        _ =>
                          'Phone\'s '
                              '(${Settings.phone24Hour() ? 24 : 12} h)',
                      }),
                    ),
                ],
                onChanged: (f) {
                  if (f != null) settings.clockFormat = f;
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// One axis of the picture's offset, -[Settings.maxPan] to [Settings.maxPan].
class _PanSlider extends StatelessWidget {
  const _PanSlider({
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final int value;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    const max = Settings.maxPan;
    final mono = Theme.of(context).textTheme.bodyLarge
        ?.copyWith(fontFamily: monoFamily);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        children: [
          SizedBox(width: 24, child: Text(label, style: mono)),
          Expanded(
            child: Slider(
              min: -max.toDouble(),
              max: max.toDouble(),
              divisions: 2 * max,
              value: value.toDouble(),
              label: '$value',
              onChanged: (v) => onChanged(v.round()),
            ),
          ),
          SizedBox(
            width: 40,
            child: Text('$value', textAlign: TextAlign.end, style: mono),
          ),
        ],
      ),
    );
  }
}
