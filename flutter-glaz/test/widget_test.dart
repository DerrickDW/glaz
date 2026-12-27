import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:glaz/frame/protocol.dart';
import 'package:glaz/main.dart';
import 'package:glaz/screens/agent_screen.dart';
import 'package:glaz/screens/app_settings_screen.dart';
import 'package:glaz/screens/assistant_screen.dart';
import 'package:glaz/screens/menu_screen.dart';
import 'package:glaz/services/agent.dart';
import 'package:glaz/services/assistant.dart';
import 'package:glaz/services/module_settings.dart';
import 'package:glaz/services/services.dart';
import 'package:glaz/settings.dart';

/// A phone's window: the tabs at the bottom, not in the wide rail.
void phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(400, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

/// A window tall enough for the whole AI agent page, which sits in a
/// scrolling list on the phone.
void tall(WidgetTester tester) {
  tester.view.physicalSize = const Size(800, 2000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final dir = Directory.systemTemp.createTempSync('glaz_widget');
    await Services.start(
      photoDir: Directory('${dir.path}/photos'),
      recordingDir: Directory('${dir.path}/recordings'),
      videoDir: Directory('${dir.path}/videos'),
      readerDir: Directory('${dir.path}/reader'),
      assistantDir: Directory('${dir.path}/assistant'),
    );
  });

  testWidgets('opens on the glasses tab, not connected', (tester) async {
    await tester.pumpWidget(const GlazApp());

    expect(find.text('GLASSES'), findsOneWidget);
    expect(find.text('Not connected'), findsOneWidget);
    expect(find.text('Connect'), findsOneWidget);
    // The gestures card is below the fold of the 800x600 test screen.
    await tester.scrollUntilVisible(find.text('3 taps'), 200);
    expect(find.text('3 taps'), findsOneWidget);
  });

  testWidgets('Photos leads to the videos, none yet', (tester) async {
    await tester.pumpWidget(const GlazApp());

    await tester.tap(find.text('Photos'));
    await tester.runAsync(
      () => Future.delayed(const Duration(milliseconds: 200)),
    );
    await tester.pumpAndSettle();
    expect(find.text("From Halo's Video"), findsOneWidget);

    await tester.tap(find.text('Videos'));
    await tester.pumpAndSettle();
    // its folders are read one after another, each for real
    for (var i = 0; i < 3; i++) {
      await tester.runAsync(
        () => Future.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pumpAndSettle();
    }
    expect(find.text('VIDEOS'), findsOneWidget);
    expect(find.textContaining('No videos yet'), findsOneWidget);
  });

  testWidgets('the tabs switch', (tester) async {
    await tester.pumpWidget(const GlazApp());

    await tester.tap(find.text('Photos'));
    // the gallery reads its folder for real, outside the test's fake clock
    await tester.runAsync(
      () => Future.delayed(const Duration(milliseconds: 200)),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('No photos yet'), findsOneWidget);

    await tester.tap(find.text('Menu'));
    await tester.pumpAndSettle();
    expect(find.text('MENU'), findsOneWidget);
    expect(find.text('Camera'), findsOneWidget); // Apps starts expanded

    await tester.tap(find.text('Remote'));
    await tester.pumpAndSettle();
    expect(find.text('OK'), findsOneWidget);
    expect(
      find.text('Connect to the glasses first (Glasses tab).'),
      findsOneWidget,
    );

    await tester.tap(find.text('More'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Services'));
    await tester.pumpAndSettle();
    expect(find.text('Clock'), findsOneWidget);
    // Internet and Location: both wait for a module to be allowed
    expect(find.text('No app allowed yet: Menu tab'), findsNWidgets(2));
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.tap(find.text('About'));
    await tester.pumpAndSettle();
    expect(find.text('Open source licences'), findsOneWidget);
  });

  testWidgets('photo settings hide behind the icon by Take a photo', (
    tester,
  ) async {
    await tester.pumpWidget(const GlazApp());
    await tester.tap(find.text('Remote'));
    await tester.pumpAndSettle();

    final take = find.textContaining('Take a photo');
    await tester.scrollUntilVisible(take, 200);
    expect(find.textContaining('M, High'), findsOneWidget);
    expect(find.text('Quality'), findsNothing);

    await tester.tap(find.byTooltip('Photo settings'));
    await tester.pumpAndSettle();
    expect(find.text('Quality'), findsOneWidget);
    await tester.tap(find.text('L'));
    await tester.tap(find.text('Max'));
    await tester.pumpAndSettle();
    expect(find.textContaining('L, Max'), findsOneWidget);
    expect(Services.instance.settings.config('photo', 'resolution'), '720');
    expect(Services.instance.settings.config('photo', 'quality'), 'VERY_HIGH');
  });

  testWidgets('recording settings hide behind the icon by Record', (
    tester,
  ) async {
    phone(tester);
    await tester.pumpWidget(const GlazApp());
    await tester.tap(find.text('Remote'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.textContaining('Record  ·'), 200);
    expect(find.text('Record  ·  Speech'), findsOneWidget);

    await tester.tap(find.byTooltip('Recording settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Better'));
    await tester.pumpAndSettle();
    expect(Services.instance.settings.config('recorder', 'bits'), '16');
    expect(find.text('Save on the phone'), findsOneWidget);
    await tester.tap(find.text('Save on the phone'));
    await tester.pumpAndSettle();
    expect(Services.instance.settings.serviceOn('recordings'), isFalse);
    // the sheet away, the button says what it will do
    await tester.tapAt(const Offset(200, 20));
    await tester.pumpAndSettle();
    expect(find.text('Record  ·  Better'), findsOneWidget);
  });

  testWidgets('recording on the glasses shows everywhere, red', (tester) async {
    await tester.pumpWidget(const GlazApp());
    await tester.tap(find.text('Remote'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.textContaining('Record  ·'), 200);
    expect(find.text('REC'), findsNothing);

    final recorder = Services.instance.recorder;
    await tester.runAsync(() async {
      recorder.onMessage([recStart, 8, 8]);
      await recorder.flush();
    });
    await tester.pump();
    // the strip over the app, the button turned red with the time
    expect(find.text('REC'), findsOneWidget);
    expect(find.text('STOP'), findsOneWidget);
    expect(find.textContaining('Record  ·'), findsNothing);
    expect(find.textContaining('Stop'), findsWidgets);
    expect(find.text('0:00'), findsWidgets);
    // over a page pushed on top too
    await tester.tap(find.text('More'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Services'));
    await tester.pumpAndSettle();
    expect(find.text('REC'), findsOneWidget);

    await tester.runAsync(() async {
      recorder.onMessage([audioEnd]);
      await recorder.flush();
    });
    await tester.pump();
    expect(find.text('REC'), findsNothing);
  });

  testWidgets('Weather has a settings page with the Internet permission', (
    tester,
  ) async {
    final settings = Services.instance.settings;
    await tester.pumpWidget(const GlazApp());
    await tester.tap(find.text('Menu'));
    await tester.pumpAndSettle();

    // built already, but below the fold of the 800x600 test screen, and
    // only tappable once clear of the navigation bar
    await tester.scrollUntilVisible(
      find.text('Weather').hitTestable(),
      100,
      scrollable: find
          .descendant(
            of: find.byType(MenuScreen),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.tap(find.text('Weather'));
    await tester.pumpAndSettle();
    expect(find.text('WEATHER'), findsOneWidget);

    expect(settings.netAllowed('weather'), isFalse);
    await tester.tap(find.text('Internet access'));
    await tester.pumpAndSettle();
    expect(settings.netAllowed('weather'), isTrue);

    await tester.enterText(find.widgetWithText(TextField, 'City'), 'Minsk');
    expect(settings.config('weather', 'city'), 'Minsk');
    // let SettingsSync's debounce run out (nothing is connected to send to)
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('the AI agent page: a provider fills the server and model', (
    tester,
  ) async {
    tall(tester);
    final settings = Services.instance.settings;
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: AgentSettings())),
    );
    expect(find.text('Self-hosted (Hermes, Ollama, LM Studio)'), findsOne);
    await tester.enterText(
      find.widgetWithText(TextField, 'Server'),
      'http://192.168.1.20:11434',
    );

    await tester.tap(find.text('Self-hosted (Hermes, Ollama, LM Studio)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Anthropic').last);
    await tester.pumpAndSettle();
    expect(settings.agentProvider, 'anthropic');
    // the preset's own, shown as hints in the emptied fields
    expect(find.text('https://api.anthropic.com'), findsOne);
    expect(find.text('claude-sonnet-4-5'), findsOne);
    expect(find.text('http://192.168.1.20:11434'), findsNothing);
    await tester.enterText(find.widgetWithText(TextField, 'Key'), 'sk-ant');
    expect(settings.agentKey, 'sk-ant');
    expect(agentFrom(settings), isA<AnthropicAgent>());

    await tester.tap(find.text('Anthropic'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Self-hosted (Hermes, Ollama, LM Studio)').last);
    await tester.pumpAndSettle();
    expect(find.text('http://192.168.1.20:11434'), findsOne);
    expect(settings.agentKey, isEmpty);
  });

  testWidgets('the AI agent page: headers and an extra body, checked', (
    tester,
  ) async {
    tall(tester);
    final settings = Services.instance.settings;
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: AgentSettings())),
    );
    await tester.tap(find.text('Add header'));
    await tester.pump();
    await tester.enterText(find.widgetWithText(TextField, 'Value'), 'on');
    expect(settings.agentHeaders, isEmpty, reason: 'no name yet');
    await tester.enterText(find.widgetWithText(TextField, 'Name'), 'X Search');
    await tester.pump();
    expect(find.textContaining('letters, digits and - only'), findsOne);
    await tester.enterText(find.widgetWithText(TextField, 'Name'), 'X-Search');
    await tester.pump();
    expect(find.textContaining('letters, digits'), findsNothing);
    expect(settings.agentHeaders, [('X-Search', 'on')]);
    // the value masked, as the key
    final value = tester.widget<TextField>(
      find.widgetWithText(TextField, 'Value'),
    );
    expect(value.obscureText, isTrue);

    final body = find.widgetWithText(TextField, 'Extra body (JSON)');
    await tester.enterText(body, '{"temperature": ');
    await tester.pump();
    expect(find.textContaining('not JSON'), findsOne);
    await tester.enterText(body, '{"messages": []}');
    await tester.pump();
    expect(find.textContaining("the phone's own"), findsOne);
    await tester.enterText(body, '{"temperature": 0.3}');
    await tester.pump();
    expect(find.textContaining('not JSON'), findsNothing);
    expect(settings.agentBody, '{"temperature": 0.3}');

    await tester.tap(find.byTooltip('Remove'));
    await tester.pump();
    expect(settings.agentHeaders, isEmpty);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets("the system prompt: glaz's own shown, edited, reset", (
    tester,
  ) async {
    phone(tester);
    final settings = Services.instance.settings;
    await tester.pumpWidget(
      MaterialApp(home: AssistantPromptScreen(Services.instance.assistant)),
    );
    final field = find.widgetWithText(TextField, 'Prompt');
    expect(
      tester.widget<TextField>(field).controller!.text,
      defaultPromptTemplate,
    );
    expect(find.textContaining("glaz's own prompt"), findsOne);
    expect(find.textContaining('{commands}  @open'), findsOne);

    await tester.enterText(field, 'Be a pirate.\n{commands}');
    await tester.pump();
    expect(settings.assistantPrompt, 'Be a pirate.\n{commands}');
    expect(find.textContaining('Your own prompt'), findsOne);

    await tester.tap(find.byTooltip('Preview'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Be a pirate.\nYou can control'), findsOne);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Reset to default'));
    await tester.pump();
    expect(settings.assistantPrompt, isEmpty);
    expect(
      tester.widget<TextField>(field).controller!.text,
      defaultPromptTemplate,
    );
    // typed back as it was: glaz's own, which follows glaz
    await tester.enterText(field, '$defaultPromptTemplate\n');
    await tester.pump();
    expect(settings.assistantPrompt, isEmpty);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('Settings picks the accent colour Halo draws in', (tester) async {
    phone(tester);
    final settings = Services.instance.settings;
    await tester.pumpWidget(const GlazApp());
    await tester.tap(find.text('More'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();

    expect(find.text('Halo\'s screen'), findsOneWidget);
    expect(find.text('Sky blue'), findsOneWidget);
    await tester.tap(find.text('Sky blue'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pink').last);
    await tester.pumpAndSettle();
    expect(settings.config('glaz', 'accent'), 'PINK');

    await tester.ensureVisible(find.text('None'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('None'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Thin').last);
    await tester.pumpAndSettle();
    expect(settings.config('glaz', 'ring'), 'on');
    await tester.pump(const Duration(seconds: 1));
  });

  test('a saved tab order is kept, cleaned and completed', () {
    expect(tabOrderFrom(null), [
      'glasses',
      'photos',
      'recordings',
      'remote',
      'menu',
      'more',
    ]);
    expect(tabOrderFrom(['more', 'gone', 'glasses', 'more']), [
      'more',
      'glasses',
      'photos',
      'recordings',
      'remote',
      'menu',
    ]);
  });

  testWidgets('holding the bar opens its editing mode; Done closes it', (
    tester,
  ) async {
    phone(tester);
    await tester.pumpWidget(const GlazApp());
    expect(find.text('Done'), findsNothing);

    await tester.longPress(find.byType(NavigationBar));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Drag the icons to move them'), findsOneWidget);
    expect(find.text('Done'), findsOneWidget);

    await tester.tap(find.text('Done'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Done'), findsNothing);
    expect(find.byType(NavigationBar), findsOneWidget);
  });

  testWidgets('a wide window has the tabs on the left; holding them edits', (
    tester,
  ) async {
    await tester.pumpWidget(const GlazApp());
    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);

    await tester.tap(find.text('Menu'));
    await tester.pumpAndSettle();
    expect(find.text('MENU'), findsOneWidget);

    // rearranging happens at the bottom, as on the phone
    await tester.longPress(find.byType(NavigationRail));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Drag the icons to move them'), findsOneWidget);
    expect(find.byType(NavigationRail), findsNothing);
    await tester.tap(find.text('Done'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(NavigationRail), findsOneWidget);

    phone(tester);
    await tester.pump();
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.byType(NavigationRail), findsNothing);
  });

  testWidgets('the picture offset and HUD size: sliders, reset and calibrate', (
    tester,
  ) async {
    // tall enough for the whole page: the offset is below Halo's screen
    tester.view.physicalSize = const Size(400, 2200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final settings = Services.instance.settings;
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: AppSettingsScreen())),
    );
    expect(find.text('Picture offset'), findsOneWidget);
    final sliders = find.byType(Slider);
    expect(sliders, findsNWidgets(3));
    final centre = find.widgetWithText(TextButton, 'Centre');
    expect(tester.widget<TextButton>(centre).onPressed, null);

    await tester.drag(sliders.at(0), const Offset(60, 0));
    await tester.drag(sliders.at(1), const Offset(-60, 0));
    await tester.drag(sliders.at(2), const Offset(-60, 0));
    await tester.pump();
    expect(settings.panX, greaterThan(0));
    expect(settings.panY, lessThan(0));
    expect(settings.hudScale, lessThan(100));
    expect(find.text('${settings.panX}'), findsOneWidget);

    await tester.tap(centre);
    await tester.pump();
    expect((settings.panX, settings.panY, settings.hudScale), (0, 0, 100));

    // Open live calibration screen and nudge/pick a font
    await tester.tap(find.text('Calibrate'));
    await tester.pumpAndSettle();
    expect(find.text('Calibrate HUD'), findsOneWidget);
    await tester.tap(find.byTooltip('Right'));
    await tester.pump();
    expect(settings.panX, 2);
    await tester.tap(find.text('Clean large'));
    await tester.pump();
    expect(settings.config('glaz', 'font'), 'clean_l');

    settings
      ..panX = 0
      ..setConfig('glaz', 'font', 'clean');
    await tester.pump(SettingsSync.debounce);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('the clock: as the phone, until 12 or 24 h is picked', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final phone24 = Settings.phone24Hour;
    Settings.phone24Hour = () => true;
    addTearDown(() => Settings.phone24Hour = phone24);
    final settings = Services.instance.settings;
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: AppSettingsScreen())),
    );
    expect(find.text('Clock on the glasses'), findsOneWidget);
    expect(find.text('Phone\'s (24 h)'), findsOneWidget);

    await tester.ensureVisible(find.text('Phone\'s (24 h)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Phone\'s (24 h)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('12 h').last);
    await tester.pumpAndSettle();
    expect(settings.clockFormat, '12');
    expect(settings.twelveHour, isTrue);
    expect(find.text('12 h'), findsOneWidget);

    settings.clockFormat = 'auto';
    await tester.pump(SettingsSync.debounce); // the glasses' sync waits
  });
}
