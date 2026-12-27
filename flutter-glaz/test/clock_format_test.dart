import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:glaz/frame/link.dart';
import 'package:glaz/frame/protocol.dart';
import 'package:glaz/services/clock_format.dart';
import 'package:glaz/settings.dart';

import 'phone_battery_test.dart' show SentLink;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Settings settings;
  late SentLink link;
  var phone24 = true;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    phone24 = true;
    Settings.phone24Hour = () => phone24;
    settings = await Settings.load();
    link = SentLink()..state = LinkState.connected;
  });

  test('the time of day, as the glasses show it', () {
    String at(int h, int m, bool twelve) =>
        timeOfDay(DateTime(2026, 12, 27, h, m), twelveHour: twelve);
    expect(at(13, 7, false), '13:07');
    expect(at(0, 5, false), '00:05');
    expect(at(13, 7, true), '1:07 PM');
    expect(at(0, 5, true), '12:05 AM');
    expect(at(11, 59, true), '11:59 AM');
    expect(at(12, 0, true), '12:00 PM');
  });

  test('as the phone until picked', () {
    expect(settings.clockFormat, 'auto');
    expect(settings.twelveHour, isFalse);
    phone24 = false;
    expect(settings.twelveHour, isTrue);
    settings.clockFormat = '24';
    expect(settings.twelveHour, isFalse);
    settings.clockFormat = '12';
    phone24 = true;
    expect(settings.twelveHour, isTrue);
  });

  test('a value it does not know is the phone\'s', () async {
    SharedPreferences.setMockInitialValues({'clock.format': '13'});
    expect((await Settings.load()).clockFormat, 'auto');
  });

  group('the sync', () {
    test('sends the clock again when the format changes, once', () {
      ClockFormatSync(link, settings);
      settings.clockFormat = '24'; // as it was: the phone's is 24 h
      expect(link.sent, isEmpty);
      settings.clockFormat = '12';
      settings.setService('notifications', true); // another setting
      expect(link.sent.length, 1);
      expect(link.sent.single.$1, clockSet);
      expect(link.sent.single.$2.length, 8);
      expect(link.sent.single.$2[7], clockTwelveHour);
      settings.clockFormat = 'auto';
      expect(link.sent.length, 2);
      expect(link.sent.last.$2.length, 6, reason: '24 h: no flags');
    });

    test('waits for the link, and for the clock service', () {
      ClockFormatSync(link, settings);
      link.state = LinkState.disconnected;
      settings.clockFormat = '12';
      expect(link.sent, isEmpty);
      link.state = LinkState.connected;
      settings.setService('clock', false);
      settings.clockFormat = '24';
      expect(link.sent, isEmpty);
    });

    test('every clock the link sends has the format', () async {
      ClockFormatSync(link, settings);
      await link.sendClock();
      expect(link.sent.last.$2.length, 6);
      phone24 = false; // the phone's own changed: the next send has it
      await link.sendClock();
      expect(link.sent.last.$2[7], clockTwelveHour);
    });
  });
}
