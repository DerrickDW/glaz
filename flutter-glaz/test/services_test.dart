import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:glaz/frame/glyphs.dart';
import 'package:glaz/frame/link.dart';
import 'package:glaz/services/location.dart';
import 'package:glaz/services/module_settings.dart';
import 'package:glaz/services/network.dart';
import 'package:glaz/services/notifications.dart';
import 'package:glaz/settings.dart';

void main() {
  group('forGlasses', () {
    test('keeps what the font has: Cyrillic, Latin-1, «», °', () {
      expect(
        forGlasses('Встречаемся в 137 кабинете'),
        'Встречаемся в 137 кабинете',
      );
      expect(forGlasses('Щука Ёж, Ґанок, Қазақ'), 'Щука Ёж, Ґанок, Қазақ');
      expect(forGlasses('«Да» +16°C, Größe №137'), '«Да» +16°C, Größe №137');
    });

    test('maps the rest, drops other emoji, marks the unknown', () {
      expect(forGlasses('“Да” — ok… 👍🏻'), '"Да" - ok... 👍');
      expect(forGlasses('❤️ 🤦‍♂️ 🦜 🇺🇸'), '❤ 🤦  ');
      expect(forGlasses('Łódź Ść'), 'Łódz Sc');
      expect(forGlasses('日本語'), '?');
    });

    test('cutToBytes cuts between characters', () {
      expect(cutToBytes('Привет', 5), 'Пр');
      expect(cutToBytes('Привет', 137), 'Привет');
      expect(cutToBytes('ok 👍', 4), 'ok ');
    });
  });

  group('notifications', () {
    test('encode makes three UTF-8 lines, cut to 200 bytes', () {
      final bytes = NotificationService.encode('Telegram', 'Анна', 'а\nб');
      expect(utf8.decode(bytes), 'Telegram\nАнна\nа б');
      final long = NotificationService.encode('A', 'B', 'x' * 500);
      expect(long.length, NotificationService.maxBytes);
      final cyr = NotificationService.encode('A', 'B', 'ж' * 500);
      expect(cyr.length, lessThanOrEqualTo(NotificationService.maxBytes));
      expect(utf8.decode(cyr), endsWith('жж'));
    });

    test('a re-posted notification is forwarded once', () async {
      SharedPreferences.setMockInitialValues({});
      final n = NotificationService(FrameLink(), await Settings.load());
      final t = DateTime(2026, 1, 1, 13, 7);
      const tg = 'org.telegram.messenger';
      expect(n.isNew(tg, 'Анна', 'one', t), isTrue);
      expect(n.isNew(tg, 'Анна', 'two', t), isTrue);
      // the next message re-posts the earlier ones
      final later = t.add(const Duration(minutes: 1));
      expect(n.isNew(tg, 'Анна', 'one', later), isFalse);
      expect(n.isNew(tg, 'Анна', 'two', later), isFalse);
      expect(n.isNew(tg, 'Анна', 'three', later), isTrue);
      final much = later.add(NotificationService.remember * 2);
      expect(n.isNew(tg, 'Анна', 'one', much), isTrue);
    });

    test('appName', () {
      expect(NotificationService.appName('org.telegram.messenger'), 'Telegram');
      expect(NotificationService.appName('com.spotify.music'), 'Spotify');
    });

    test('onPosted filters self, empty, disabled, and duplicates', () async {
      SharedPreferences.setMockInitialValues({});
      final settings = await Settings.load();
      final n = NotificationService(FrameLink(), settings);

      // disabled by default
      n.onPosted('com.google.android.apps.messaging', 'Sam', 'Before enable');
      expect(n.kept, isEmpty);

      settings.setService('notifications', true);
      n.onPosted('dev.monkeyglaz.app', 'Self', 'ignored');
      n.onPosted('com.example.chat', '', '');
      expect(n.kept, isEmpty);

      n.onPosted('com.google.android.apps.messaging', 'Sam', 'On my way');
      expect(n.kept, hasLength(1));
      expect(n.kept.first.app, 'Messages');
      expect(n.kept.first.title, 'Sam');
      expect(n.kept.first.text, 'On my way');

      // duplicate within remember window ignored
      n.onPosted('com.google.android.apps.messaging', 'Sam', 'On my way');
      expect(n.kept, hasLength(1));

      // disabled service ignored
      settings.setService('notifications', false);
      n.onPosted('com.google.android.apps.messaging', 'Sam', 'Second msg');
      expect(n.kept, hasLength(1));
    });
  });

  group('network', () {
    late Settings settings;
    late List<http.Request> seen;

    NetworkService service(http.Response Function(http.Request) reply) =>
        NetworkService(
          FrameLink(),
          settings,
          client: MockClient((r) async {
            seen.add(r);
            return reply(r);
          }),
        );

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      settings = await Settings.load();
      seen = [];
    });

    test('403 without the permission, and nothing is fetched', () async {
      final net = service((_) => http.Response('hi', 200));
      final (status, body) = await net.answer(
        'weather',
        'GET',
        'https://x.test/',
        '',
      );
      expect(status, 403);
      expect(ascii.decode(body), 'not allowed: monkey-glaz > Menu');
      expect(seen, isEmpty);
    });

    test('403 when the service is off, even with the permission', () async {
      settings.setNetAllowed('weather', true);
      settings.setService('network', false);
      final net = service((_) => http.Response('hi', 200));
      final (status, _) = await net.answer(
        'weather',
        'GET',
        'https://x.test/',
        '',
      );
      expect(status, 403);
    });

    test('400 for other methods and schemes', () async {
      settings.setNetAllowed('weather', true);
      final net = service((_) => http.Response('hi', 200));
      expect(
        (await net.answer('weather', 'DELETE', 'https://x.test/', '')).$1,
        400,
      );
      expect(
        (await net.answer('weather', 'GET', 'file:///etc/passwd', '')).$1,
        400,
      );
    });

    test('plain http on the LAN only', () async {
      settings.setNetAllowed('weather', true);
      final net = service((_) => http.Response('hi', 200));
      final (status, body) = await net.answer(
        'weather',
        'GET',
        'http://example.com/',
        '',
      );
      expect(status, 400);
      expect(ascii.decode(body), contains('https://'));
      expect(seen, isEmpty);
      expect(
        (await net.answer('weather', 'GET', 'http://192.168.1.20/', '')).$1,
        200,
      );
    });

    test('fetches when allowed, body cut to 4 KB', () async {
      settings.setNetAllowed('weather', true);
      final net = service((_) => http.Response('y' * 10000, 200));
      final (status, body) = await net.answer(
        'weather',
        'POST',
        'https://x.test/a',
        'q=137',
      );
      expect(status, 200);
      expect(body.length, NetworkService.maxBody);
      expect(seen.single.method, 'POST');
      expect(seen.single.body, 'q=137');
    });

    test('status 0 and the reason when the request fails', () async {
      settings.setNetAllowed('weather', true);
      final net = service((_) => throw Exception('offline'));
      final (status, body) = await net.answer(
        'weather',
        'GET',
        'https://x.test/',
        '',
      );
      expect(status, 0);
      expect(ascii.decode(body), contains('offline'));
    });

    test('a request split over packets is put back together', () async {
      settings.setNetAllowed('weather', true);
      final net = service((_) => http.Response('ok', 200));
      final text = utf8.encode('weather\nGET\nhttps://wttr.in/?format=%t\n');
      net.onPacket([0x19, 7, 1, ...text.sublist(0, 10)]);
      expect(net.log, isEmpty);
      net.onPacket([0x19, 7, 0, ...text.sublist(10)]);
      await pumpEventQueue();
      expect(net.log.single.module, 'weather');
      expect(net.log.single.url, 'https://wttr.in/?format=%t');
      expect(net.log.single.status, 200);
    });
  });

  test(
    'settings go to the glasses as one line each, defaults filled in',
    () async {
      SharedPreferences.setMockInitialValues({});
      final settings = await Settings.load();
      settings.setConfig('weather', 'city', 'Minsk\nBY');
      settings.setConfig('photo', 'quality', 'HIGH');
      final lines = settingsText(settings).split('\n');
      expect(lines, contains('photo.quality=HIGH'));
      expect(lines, contains('photo.resolution=512'));
      expect(lines, contains('timeseries.interval=4'));
      expect(lines, contains('weather.city=Minsk BY'));
      expect(lines, contains('weather.country='));
      expect(lines, containsAll(['glaz.pan_x=0', 'glaz.pan_y=0']));
    },
  );

  test('the display pan and scale go too, kept within bounds', () async {
    SharedPreferences.setMockInitialValues({});
    final settings = await Settings.load();
    settings
      ..panX = -12
      ..panY = 137
      ..hudScale = 60;
    final lines = settingsText(settings).split('\n');
    expect(
      lines,
      containsAll(['glaz.pan_x=-12', 'glaz.pan_y=50', 'glaz.scale=75']),
    );
  });

  test("the app's own settings go as glaz lines, Halo's accent, ring, font and scale", () async {
    SharedPreferences.setMockInitialValues({});
    final settings = await Settings.load();
    var lines = settingsText(settings).split('\n');
    expect(
      lines,
      containsAll([
        'glaz.accent=SKYBLUE',
        'glaz.ring=off',
        'glaz.font=clean',
        'glaz.scale=100',
      ]),
    );
    settings.setConfig('glaz', 'accent', 'PINK');
    settings.setConfig('glaz', 'ring', 'on');
    lines = settingsText(settings).split('\n');
    expect(lines, containsAll(['glaz.accent=PINK', 'glaz.ring=on']));
    expect(lines.where((l) => l.startsWith('glaz.')), hasLength(6));
  });

  group('location', () {
    final fix = (
      lat: 53.902735,
      lon: 27.555691,
      accuracy: 137.0,
      at: DateTime(2026, 10, 15, 12),
    );

    test('the answer packs into 14 bytes, microdegrees, big-endian', () {
      final b = ByteData.sublistView(
        encodeFix(7, fixOk, fix, DateTime(2026, 10, 15, 12, 0, 42)),
      );
      expect(b.lengthInBytes, 14);
      expect(b.getUint8(0), 7);
      expect(b.getUint8(1), fixOk);
      expect(b.getInt32(2), 53902735);
      expect(b.getInt32(6), 27555691);
      expect(b.getUint16(10), 137);
      expect(b.getUint16(12), 42);
      // a refusal carries no position at all
      expect(encodeFix(7, fixNotAllowed, fix).sublist(2), everyElement(0));
    });

    test('only the modules allowed, only with the service on', () async {
      SharedPreferences.setMockInitialValues({});
      final settings = await Settings.load();
      var asked = 0;
      final loc = LocationService(
        FrameLink(),
        settings,
        locate: () async {
          asked++;
          return fix;
        },
      );
      expect((await loc.answer('weather')).$1, fixNotAllowed);
      settings.setLocAllowed('weather', true);
      expect((await loc.answer('weather')).$1, fixOk);
      expect((await loc.answer('files')).$1, fixNotAllowed);
      settings.setService('location', false);
      expect((await loc.answer('weather')).$1, fixNotAllowed);
      expect(asked, 1, reason: 'the phone is not asked for a refusal');
    });

    test('no fix on the phone is reported as such', () async {
      SharedPreferences.setMockInitialValues({});
      final settings = await Settings.load()
        ..setLocAllowed('weather', true);
      final loc = LocationService(
        FrameLink(),
        settings,
        locate: () async => null,
      );
      await loc.onRequest([0x1C, 3, ...utf8.encode('weather')]);
      expect(loc.log.single.module, 'weather');
      expect(loc.log.single.status, fixUnavailable);
    });
  });
}
