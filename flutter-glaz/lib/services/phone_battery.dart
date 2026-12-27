import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../frame/link.dart';
import '../settings.dart';

/// The phone's battery, shown on Halo's clock of a press next to the
/// glasses' own (docs/HALO.md). Android tells the percent and each change
/// of it (PhoneBattery.kt); it rides on the clock (CLOCK_SET's seventh
/// byte), sent again whenever the percent changes. Elsewhere, and in
/// tests, there is no channel: the clock goes without it.
class PhoneBattery {
  PhoneBattery(this.link, this.settings);

  final FrameLink link;
  final Settings settings;

  static const channel = MethodChannel('glaz/battery');

  Future<void> attach() async {
    channel.setMethodCallHandler((call) async {
      final level = call.arguments;
      if (call.method == 'level' && level is int) changed(level);
      return null;
    });
    try {
      // the next connect sends it with the clock
      link.phoneBattery = await channel.invokeMethod<int>('level');
    } on MissingPluginException {
      return; // not Android, or a test
    } on PlatformException {
      return;
    }
  }

  /// A new percent: the glasses hear it with the clock, unless the clock
  /// is off.
  @visibleForTesting
  void changed(int level) {
    if (level == link.phoneBattery) return;
    link.phoneBattery = level;
    if (link.connected && settings.serviceOn('clock')) {
      link.sendClock(log: false);
    }
  }
}
