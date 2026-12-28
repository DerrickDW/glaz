import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/tips.dart';
import '../theme.dart';
import '../widgets/pixel_logo.dart';

/// Kept equal to `version:` in pubspec.yaml by test/version_test.dart.
const appVersion = '4.40.2';

const _repoUrl = 'https://github.com/DerrickDW/monkey-glaz';
const _privacyUrl = '$_repoUrl/blob/halo-apps/PRIVACY.md';

bool _licensesRegistered = false;

void _registerAppLicenses() {
  if (_licensesRegistered) return;
  _licensesRegistered = true;
  LicenseRegistry.addLicense(() async* {
    yield const LicenseEntryWithLineBreaks(
      ['monkey-glaz'],
      'BSD 3-Clause License\n\n'
      'Copyright (c) 2026, Anton Vasiljev\n'
      'Copyright (c) 2026, Derrick Welch\n\n'
      'monkey-glaz is based on glaz (https://github.com/antono/glaz). '
      'It is not made or endorsed by the authors of glaz or by Brilliant Labs.\n\n'
      'Redistribution and use in source and binary forms, with or without '
      'modification, are permitted provided that the conditions of the '
      'BSD 3-Clause License are met.',
    );
    yield const LicenseEntryWithLineBreaks(
      ['Noa camera pipeline (glaz_cam.halo.lua)'],
      'Apache License, Version 2.0\n'
      'Copyright 2024-2026 Brilliant Labs Ltd.\n'
      'https://github.com/brilliantlabsAR/noa-app\n\n'
      'Includes the Halo libmpix camera pipeline configuration from Noa '
      '(debayer_2x2, correct_black_level, correct_white_balance, jpeg_encode), '
      'adapted to monkey-glaz Lua. The Noa, Halo and Brilliant Labs names and '
      'logos are not licensed under the Apache License.',
    );
    yield const LicenseEntryWithLineBreaks(
      ['Noto Sans (rasterised Halo font bitmaps)'],
      'SIL Open Font License, Version 1.1\n'
      'Copyright 2022 The Noto Project Authors\n'
      'https://notofonts.github.io/',
    );
  });
}

/// The third tab: what this is, privacy, source, tips, versions, licences.
class AboutScreen extends StatelessWidget {
  const AboutScreen({super.key});

  void _copy(BuildContext context, String label, String value) {
    Clipboard.setData(ClipboardData(text: value));
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('$label link copied')));
  }

  void _openTips(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (_) => const _TipSheet(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final muted = text.bodyMedium?.copyWith(color: FrameColors.grey);
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 24, 16, 24),
      children: [
        const Center(child: PixelLogo(size: 96, alive: false)),
        const SizedBox(height: 12),
        Center(child: Text('monkey-glaz $appVersion', style: text.titleMedium)),
        const SizedBox(height: 24),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Text(
              'monkey-glaz is a free, open-source menu and app suite for the '
              'Brilliant Labs Halo and Frame smart glasses, based on glaz. '
              'Apps run on the glasses in Lua and are driven by taps, head '
              'tilts, and Halo\'s temple button. This companion connects over '
              'Bluetooth, saves your photos, videos and recordings locally, '
              'sets the clock, forwards notifications, and connects to the AI '
              'provider you choose.',
              style: muted,
            ),
          ),
        ),
        const SizedBox(height: 16),
        Card(
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              const ListTile(
                leading: Icon(Icons.visibility, color: FrameColors.skyBlue),
                title: Text('Glasses'),
                subtitle: Text('Brilliant Labs Halo and Frame'),
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(
                  Icons.shield_outlined,
                  color: FrameColors.lightGreen,
                ),
                title: const Text('Privacy — no data collected'),
                subtitle: const Text(
                  'No analytics, no telemetry, no ads, no accounts. '
                  'Tap to copy the privacy policy link.',
                ),
                trailing: const Icon(Icons.copy, size: 18),
                onTap: () => _copy(context, 'Privacy policy', _privacyUrl),
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.code, color: FrameColors.skyBlue),
                title: const Text('Source code'),
                subtitle: const Text('github.com/DerrickDW/monkey-glaz'),
                trailing: const Icon(Icons.copy, size: 18),
                onTap: () => _copy(context, 'Source code', _repoUrl),
              ),
              if (TipService.supported) ...[
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(
                    Icons.volunteer_activism_outlined,
                    color: FrameColors.pink,
                  ),
                  title: const Text('Support monkey-glaz'),
                  subtitle: const Text('Optional tip via Google Play'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => _openTips(context),
                ),
              ],
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.gavel, color: FrameColors.skyBlue),
                title: const Text('Open source licences'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () {
                  _registerAppLicenses();
                  showLicensePage(
                    context: context,
                    applicationName: 'monkey-glaz',
                    applicationVersion: appVersion,
                    applicationIcon: const Padding(
                      padding: EdgeInsets.all(8),
                      child: PixelLogo(size: 64, alive: false),
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _TipSheet extends StatefulWidget {
  const _TipSheet();

  @override
  State<_TipSheet> createState() => _TipSheetState();
}

class _TipSheetState extends State<_TipSheet> {
  final _tips = TipService();

  @override
  void initState() {
    super.initState();
    _tips.load();
  }

  @override
  void dispose() {
    _tips.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final muted = text.bodyMedium?.copyWith(color: FrameColors.grey);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        child: ListenableBuilder(
          listenable: _tips,
          builder: (context, _) => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Support monkey-glaz', style: text.titleMedium),
              const SizedBox(height: 6),
              Text(
                'monkey-glaz is 100% free, open source, and collects zero '
                'data. Tips are completely optional and processed by Google Play.',
                style: muted,
              ),
              const SizedBox(height: 16),
              if (_tips.thankYou)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text(
                    'Thank you for supporting monkey-glaz!',
                    style: text.bodyMedium?.copyWith(
                      color: FrameColors.lightGreen,
                    ),
                  ),
                ),
              if (_tips.error != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text(
                    _tips.error!,
                    style: text.bodySmall?.copyWith(color: FrameColors.red),
                  ),
                ),
              if (_tips.loading)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 16),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (!_tips.available || _tips.options.isEmpty)
                Text(
                  'Play Store tips are not available on this install yet.',
                  style: muted,
                )
              else
                for (final o in _tips.options)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: FilledButton.tonal(
                      onPressed: _tips.busy ? null : () => _tips.tip(o),
                      child: Row(
                        children: [
                          Expanded(child: Text(o.title)),
                          Text(o.price),
                        ],
                      ),
                    ),
                  ),
            ],
          ),
        ),
      ),
    );
  }
}
