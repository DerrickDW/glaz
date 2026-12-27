import 'package:flutter/material.dart';

import '../services/services.dart';
import '../settings.dart';
import '../theme.dart';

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
          const SizedBox(height: 16),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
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
                Align(
                  alignment: Alignment.centerRight,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                    child: TextButton(
                      onPressed: settings.panX == 0 && settings.panY == 0
                          ? null
                          : () => settings
                              ..panX = 0
                              ..panY = 0,
                      child: const Text('Centre'),
                    ),
                  ),
                ),
              ],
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
