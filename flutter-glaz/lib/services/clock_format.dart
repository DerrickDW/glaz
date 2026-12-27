import '../frame/link.dart';
import '../settings.dart';

/// A time of day as the glasses show it, as glaz.lua's clock_text:
/// '13:07', or with a 12-hour clock '1:07 PM'.
String timeOfDay(DateTime t, {required bool twelveHour}) {
  final m = t.minute.toString().padLeft(2, '0');
  if (!twelveHour) return '${t.hour.toString().padLeft(2, '0')}:$m';
  return '${(t.hour + 11) % 12 + 1}:$m ${t.hour < 12 ? 'AM' : 'PM'}';
}

/// Keeps the glasses' clock in the format picked in More > Settings
/// (Settings.clockFormat). It goes with the time (CLOCK_SET's flags,
/// docs/PROTOCOL.md), so it costs no SETTINGS_SET, which the glasses
/// write to flash, and is sent again as soon as the format changes. The
/// phone's own 24-hour setting, followed until the user picks one, is
/// read with each send: the time goes again with every STATUS answer,
/// once a minute, so a change there reaches the glasses within a minute.
class ClockFormatSync {
  ClockFormatSync(this.link, this.settings) : _was = settings.twelveHour {
    link.twelveHour = () => settings.twelveHour;
    settings.addListener(_changed);
  }

  final FrameLink link;
  final Settings settings;
  bool _was;

  void _changed() {
    final now = settings.twelveHour;
    if (now == _was) return;
    _was = now;
    if (link.connected && settings.serviceOn('clock')) {
      link.sendClock(log: false);
    }
  }
}
