import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:glaz/frame/link.dart';
import 'package:glaz/frame/protocol.dart';
import 'package:glaz/services/phone_battery.dart';
import 'package:glaz/settings.dart';

/// Keeps the payloads that would go to the glasses.
class SentLink extends FrameLink {
  final sent = <(int, List<int>)>[];

  @override
  Future<void> send(
    int code,
    List<int> payload, {
    bool duringTask = false,
    bool log = true,
  }) {
    sent.add((code, payload));
    return Future.value();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final now = DateTime.fromMillisecondsSinceEpoch(1793101020 * 1000);

  test('the clock is six bytes, seven with the phone battery', () {
    final plain = clockPayload(now);
    expect(plain.length, 6);
    expect(plain.sublist(0, 4), [0x6A, 0xE0, 0x8C, 0xDC]);
    final with37 = clockPayload(now, phoneBattery: 37);
    expect(with37.length, 7);
    expect(with37.sublist(0, 6), plain);
    expect(with37[6], 37);
    expect(clockPayload(now, phoneBattery: 140)[6], 100);
  });

  test('a 12-hour clock adds the flags, the battery 255 when not known', () {
    final plain = clockPayload(now);
    final twelve = clockPayload(now, phoneBattery: 37, twelveHour: true);
    expect(twelve.length, 8);
    expect(twelve.sublist(0, 7), clockPayload(now, phoneBattery: 37));
    expect(twelve[7], clockTwelveHour);
    final unknown = clockPayload(now, twelveHour: true);
    expect(unknown.sublist(0, 6), plain);
    expect(unknown.sublist(6), [255, clockTwelveHour]);
  });

  group('a new percent', () {
    late Settings settings;
    late SentLink link;
    late PhoneBattery battery;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      settings = await Settings.load();
      link = SentLink()..state = LinkState.connected;
      battery = PhoneBattery(link, settings);
    });

    test('goes to the glasses with the clock, once', () {
      battery.changed(80);
      battery.changed(80);
      expect(link.phoneBattery, 80);
      expect(link.sent.length, 1);
      expect(link.sent.single.$1, clockSet);
      expect(link.sent.single.$2.length, 7);
      expect(link.sent.single.$2[6], 80);
      battery.changed(79);
      expect(link.sent.length, 2);
    });

    test('waits for the link', () {
      link.state = LinkState.disconnected;
      battery.changed(55);
      expect(link.sent, isEmpty);
      expect(link.phoneBattery, 55, reason: 'the connect sends it');
    });
  });
}
