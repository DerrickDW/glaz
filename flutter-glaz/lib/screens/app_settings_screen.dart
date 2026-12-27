import 'package:flutter/material.dart';

import '../glasses_menu.dart';
import '../services/services.dart';
import '../theme.dart';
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
            child: Text('Colour on Halo', style: text.titleMedium),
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
              'draw has them. Frame keeps its colours.',
              style: text.bodySmall?.copyWith(color: FrameColors.grey),
            ),
          ),
        ],
      ),
    );
  }
}
