import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:glaz/frame/halo_speaker.dart';
import 'package:glaz/frame/link.dart';
import 'package:glaz/frame/model.dart';
import 'package:glaz/frame/protocol.dart';
import 'package:glaz/services/agent.dart';
import 'package:glaz/services/agent_files.dart';
import 'package:glaz/services/assistant.dart';
import 'package:glaz/services/glasses_lua.dart';
import 'package:glaz/services/photos.dart';
import 'package:glaz/services/recordings.dart';
import 'package:glaz/services/transcripts.dart';
import 'package:glaz/services/voice.dart';
import 'package:glaz/settings.dart';

import 'halo_speaker_test.dart' show wavTone;
import 'speech_test.dart' show FakeTranscriber;

/// Keeps what would go to the glasses.
class SentLink extends FrameLink {
  final sent = <(int, String)>[];

  @override
  Future<void> send(
    int code,
    List<int> payload, {
    bool duringTask = false,
    bool log = true,
  }) {
    sent.add((code, utf8.decode(payload, allowMalformed: true)));
    return Future.value();
  }
}

/// A link whose NOTIFY fails, as a Bluetooth write can.
class FailingLink extends SentLink {
  @override
  Future<void> send(
    int code,
    List<int> payload, {
    bool duringTask = false,
    bool log = true,
  }) {
    if (code == notify) return Future.error(Exception('GATT write failed'));
    return super.send(code, payload, duringTask: duringTask, log: log);
  }
}

class FakeAgent implements Agent {
  FakeAgent(this.reply);
  String reply;

  /// Answered first, one an ask, before [reply].
  List<String> replies = [];
  final asked = <List<AgentMessage>>[];

  @override
  Future<String> ask(List<AgentMessage> messages, {Duration? wait}) async {
    asked.add(messages);
    return replies.isNotEmpty ? replies.removeAt(0) : reply;
  }
}

class FakeVoice implements Voice {
  FakeVoice(this.now);
  Headphones now;
  final said = <(String, String)>[];
  int stops = 0;

  @override
  Future<Headphones> headphones() async => now;

  @override
  Future<bool> speak(String text, String language) async {
    if (!now.ok) return false;
    said.add((text, language));
    return true;
  }

  /// What [synthesize] gives; null: it could not.
  Uint8List? wav;
  final made = <(String, String)>[];

  @override
  Future<Uint8List?> synthesize(String text, String language) async {
    made.add((text, language));
    return wav;
  }

  @override
  Future<void> stop() async => stops++;
}

/// A speaker on the glasses that keeps what it is given to play.
class FakeSpeaker extends HaloSpeaker {
  FakeSpeaker(FrameLink link) : super(link, GlassesLua(link));
  bool has = true;
  final played = <int>[];
  int stops = 0;

  @override
  bool get available => has;

  /// Why it will not start, as the glasses say; null: it plays.
  String? refuse;

  @override
  Future<bool> play(Uint8List pcm, {int rate = HaloSpeaker.speechRate}) async {
    startError = refuse;
    if (refuse != null) return false;
    played.add(pcm.length);
    return true;
  }

  @override
  Future<void> stop() async => stops++;
}

class FakeQueries implements AgentQueries {
  final ran = <GlassesCommand>[];

  @override
  bool handles(String command) => GlazFiles.commands.contains(command);

  @override
  Future<QueryResult> run(GlassesCommand c) async {
    ran.add(c);
    return QueryResult(
      'result of $c',
      c.name == 'photo'
          ? [
              Uint8List.fromList([1, 3, 7]),
            ]
          : [],
    );
  }
}

void main() {
  group('splitReply', () {
    test('commands out, text kept', () {
      final (text, commands) = splitReply(
        '@open weather\nСейчас покажу.\n`@set weather.city=Minsk`\n',
      );
      expect(text, 'Сейчас покажу.');
      expect(commands, const [
        GlassesCommand('open', 'weather'),
        GlassesCommand('set', 'weather.city=Minsk'),
      ]);
    });

    test('an @ inside a sentence is text', () {
      final (text, commands) = splitReply('Write to me @home');
      expect(text, 'Write to me @home');
      expect(commands, isEmpty);
    });
  });

  group('wrapForGlasses', () {
    test('lines of at most 26 characters, Cyrillic kept', () {
      final out = wrapForGlasses('Встречаемся в 137 кабинете на третьем этаже');
      for (final line in out.split('\n')) {
        expect(line.length, lessThanOrEqualTo(26));
      }
      expect(
        out.replaceAll('\n', ' '),
        'Встречаемся в 137 кабинете на третьем этаже',
      );
    });

    test('cut at maxLines, ending in ..', () {
      final out = wrapForGlasses('word ' * 100, maxLines: 3);
      final lines = out.split('\n');
      expect(lines, hasLength(3));
      expect(lines.last, endsWith('..'));
    });
  });

  group('assistant', () {
    late Settings settings;
    late SentLink link;
    late FakeAgent agent;
    late AssistantService assistant;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      settings = await Settings.load();
      link = SentLink();
      agent = FakeAgent('@open weather\nСейчас покажу.');
      assistant = AssistantService(
        link,
        settings,
        FakeTranscriber(),
        agent: (_) => agent,
      );
    });

    String? last(int code) =>
        link.sent.lastWhere((s) => s.$1 == code, orElse: () => (0, '')).$2;

    test('sound in, question to the agent, commands run', () async {
      assistant.onMessage([recStart, 8, 8, forAssistant]);
      expect(assistant.state, AssistantState.listening);
      assistant.onMessage([audioChunk, 1, 2, 3]);
      assistant.onMessage([audioEnd, 4]);
      await pumpEventQueue();

      // FakeTranscriber hears each piece as its number
      expect(agent.asked.single.last.content, '1 2');
      expect(agent.asked.single.first.role, 'system');
      expect(last(appOpen), 'weather');
      expect(assistant.turns.single.answer, 'Сейчас покажу.');
      expect(assistant.state, AssistantState.idle);
    });

    test('the answer goes to Assistant when nothing else opens', () async {
      agent.reply = 'Сорок два.';
      await assistant.ask('Сколько?');
      expect(last(appOpen), 'assistant\nt:0:2:1\nQ|Сколько?\nA|Сорок два.');
      expect(last(moduleCall), 'assistant\nt:1:1:1\nQ|Сколько?');
    });

    test('only the apps last uploaded are offered and opened', () async {
      String prompt() => agent.asked.last.first.content;
      agent.reply = '@open stopwatch';
      // no upload seen yet: the switches in Menu
      settings.setInstalled('reader', false);
      await assistant.ask('?');
      expect(prompt(), contains('- stopwatch ('));
      expect(prompt(), isNot(contains('- reader (')));

      // switched off after an upload: still on the glasses
      settings.setUploaded(link.model.name, ['stopwatch', 'tuner']);
      settings.setInstalled('stopwatch', false);
      await assistant.ask('?');
      expect(prompt(), contains('- stopwatch ('));
      expect(last(appOpen), 'stopwatch');

      // uploaded since, without it
      settings.setUploaded(link.model.name, ['tuner', 'uptime']);
      link.sent.clear();
      await assistant.ask('?');
      expect(prompt(), contains('- tuner ('));
      expect(prompt(), isNot(contains('- stopwatch (')));
      expect(prompt(), isNot(contains('- reader (')));
      expect(
        link.sent.where((s) => s.$1 == appOpen && s.$2 == 'stopwatch'),
        isEmpty,
      );
    });

    test('on Halo the chat is wrapped to its round screen\'s lines', () async {
      link.name = 'Halo AC';
      expect(link.model, GlassesModel.halo);
      agent.reply = 'It looks like a bottle of Olay sunscreen.';
      await assistant.ask('What is it?');
      // longer than Halo's three rows: sent from its start, to be read on
      final shown = last(appOpen)!.split('\n');
      expect(shown[1], 't:0:6:2:2');
      expect(shown.skip(2), [
        'A|It looks',
        'A|like a',
        'A|bottle of',
        'A|Olay',
      ]);
      for (final l in assistant.glassesLines(assistant.current!)) {
        expect(l.length - 2, lessThanOrEqualTo(GlassesModel.haloColumns));
      }
      expect(agent.asked.last.first.content, contains('Brilliant Labs Halo'));
      expect(agent.asked.last.first.content, contains('three lines of 11'));
      // Frame's lines are as long as ever
      link.name = 'Frame';
      expect(
        assistant.glassesLines(assistant.current!).last,
        'A|Olay sunscreen.',
      );
    });

    test('the text of an answer that opens an app comes over it', () async {
      agent.reply = '@open weather\nThe weather in Minsk.';
      await assistant.ask('Weather?');
      expect(last(appOpen), 'weather');
      expect(last(notify), contains('The weather in Minsk.'));
      expect(link.sent.last.$1, notify);

      // nothing to say: no notification
      link.sent.clear();
      agent.reply = '@open weather';
      await assistant.ask('Weather?');
      expect(last(appOpen), 'weather');
      expect(link.sent.where((s) => s.$1 == notify), isEmpty);
    });

    test('commands only when the wearer asks, none when not allowed', () async {
      String prompt() => agent.asked.last.first.content;
      agent.reply = '@open weather\n@set weather.city=Minsk\nIt is warm.';
      await assistant.ask('Is it warm?');
      expect(prompt(), contains('@open <app>'));
      expect(prompt(), contains('only when the wearer asks'));
      expect(last(appOpen), 'weather');

      settings.agentCommands = false;
      link.sent.clear();
      agent.reply = '@notify Hi\n@set weather.city=Paris\nIt is warm.';
      await assistant.ask('Is it warm?');
      expect(prompt(), isNot(contains('@open <app>')));
      expect(prompt(), contains('cannot control the glasses'));
      // not run, the text on the Assistant's screen
      expect(link.sent.where((s) => s.$1 == notify), isEmpty);
      expect(settings.config('weather', 'city'), 'Minsk');
      expect(last(appOpen), endsWith('A|It is warm.'));
      expect(assistant.turns.last.commands, isEmpty);
    });

    test('heard in its own language, the recordings\' until picked', () {
      final t = FakeTranscriber();
      final a = AssistantService(link, settings, t, agent: (_) => agent);
      settings.speechLanguage = 'de-DE';
      a.onMessage([recStart, 16, 8, forAssistant]);
      expect(t.language, 'de-DE');
      settings.assistantLanguage = 'ru-RU';
      a.onMessage([recStart, 16, 8, forAssistant]);
      expect(t.language, 'ru-RU');
      expect(settings.speechLanguage, 'de-DE');
    });

    test('dropped on the glasses: nothing is asked', () async {
      assistant.onMessage([recStart, 16, 8, forAssistant]);
      assistant.onMessage([audioChunk, 1, 2]);
      assistant.onMessage([recDrop]);
      await pumpEventQueue();
      expect(agent.asked, isEmpty);
      expect(assistant.state, AssistantState.idle);
    });

    test('dropped while the agent thinks: its answer is thrown away', () async {
      final asked = assistant.ask('Сколько?');
      assistant.onMessage([recDrop]);
      await asked;
      expect(agent.asked, hasLength(1));
      expect(link.sent.where((s) => s.$1 == appOpen), isEmpty);
    });

    test('read aloud in headphones, as written, not transliterated', () async {
      final voice = FakeVoice(const Headphones(true, name: 'Buds'));
      final a = AssistantService(
        link,
        settings,
        FakeTranscriber(),
        agent: (_) => agent,
        voice: voice,
      );
      settings.assistantLanguage = 'ru-RU';
      agent.reply = 'Сорок два.';
      await a.ask('Сколько?');
      expect(voice.said, [('Сорок два.', 'ru-RU')]);
    });

    test('not read aloud to a speaker, nor when switched off', () async {
      final voice = FakeVoice(
        const Headphones(false, why: "the phone's loudspeaker"),
      );
      final a = AssistantService(
        link,
        settings,
        FakeTranscriber(),
        agent: (_) => agent,
        voice: voice,
      );
      agent.reply = 'Сорок два.';
      await a.ask('Сколько?');
      expect(voice.said, isEmpty);
      voice.now = const Headphones(true);
      settings.assistantSpeaks = false;
      await a.ask('Сколько?');
      expect(voice.said, isEmpty);
      // the glasses' screen has it all the same
      expect(link.sent.last.$1, appOpen);
      expect(link.sent.last.$2, endsWith('A|Сорок два.'));
    });

    test('read aloud on the glasses\' own speaker when they have one, '
        'though Android would send it to Halo over LE Audio; headphones '
        'first only when asked for', () async {
      // Halo's LE Audio takes the speech and can play nothing
      final voice = FakeVoice(const Headphones(true, name: 'Halo AC'))
        ..wav = wavTone(rate: 24000, ms: 500);
      final speaker = FakeSpeaker(link);
      final a = AssistantService(
        link,
        settings,
        FakeTranscriber(),
        agent: (_) => agent,
        voice: voice,
        speaker: speaker,
      );
      settings.assistantLanguage = 'ru-RU';
      agent.reply = 'Сорок два.';
      expect((await a.whereSpoken())!.name, "the glasses' speaker");
      await a.ask('Сколько?');
      expect(voice.said, isEmpty);
      expect(voice.made, [('Сорок два.', 'ru-RU')]);
      expect(speaker.played, [4000 * 2]); // 0.5 s at 8 kHz

      // headphones first: Halo over LE Audio, where Android sends it
      settings.assistantHeadphonesFirst = true;
      voice.made.clear();
      expect((await a.whereSpoken())!.name, 'Halo AC');
      await a.ask('Сколько?');
      expect(voice.said, [('Сорок два.', 'ru-RU')]);
      expect(voice.made, isEmpty);
      expect(speaker.played, hasLength(1));

      // and Android would say it out loud: the glasses' speaker instead
      voice.now = const Headphones(false, why: "the phone's loudspeaker");
      voice.said.clear();
      expect((await a.whereSpoken())!.name, "the glasses' speaker");
      await a.ask('Сколько?');
      expect(voice.said, isEmpty);
      expect(voice.made, [('Сорок два.', 'ru-RU')]);
      expect(speaker.played, hasLength(2));

      // no speaker on these glasses: nothing said
      settings.assistantHeadphonesFirst = false;
      speaker.has = false;
      voice.made.clear();
      await a.ask('Сколько?');
      expect(voice.made, isEmpty);
      expect(speaker.played, hasLength(2));
      expect((await a.whereSpoken())!.ok, isFalse);

      // no speaker, headphones: in them, whatever the setting
      voice.now = const Headphones(true, name: 'Buds');
      await a.ask('Сколько?');
      expect(voice.said, [('Сорок два.', 'ru-RU')]);

      // switched off: nothing made
      speaker.has = true;
      settings.assistantSpeaks = false;
      await a.ask('Сколько?');
      expect(voice.made, isEmpty);
    });

    test('the glasses\' speaker held by LE Audio: read where Android sends '
        'it, LE Audio streaming there', () async {
      final voice = FakeVoice(const Headphones(true, name: 'Halo AC'))
        ..wav = wavTone(rate: 24000, ms: 500);
      final speaker = FakeSpeaker(link)
        ..refuse = 'Failed to initialize speaker (may be occupied by LE Audio)';
      final a = AssistantService(
        link,
        settings,
        FakeTranscriber(),
        agent: (_) => agent,
        voice: voice,
        speaker: speaker,
      );
      agent.reply = 'It is 274.';
      await a.ask('?');
      expect(voice.made, hasLength(1));
      expect(voice.said, [('It is 274.', settings.assistantLanguage)]);

      // no headphones either: not said
      voice.now = const Headphones(false, why: "the phone's loudspeaker");
      voice.said.clear();
      await a.ask('?');
      expect(voice.said, isEmpty);
    });

    test('a new question stops the glasses\' speaker too', () async {
      final speaker = FakeSpeaker(link);
      final a = AssistantService(
        link,
        settings,
        FakeTranscriber(),
        agent: (_) => agent,
        voice: FakeVoice(const Headphones(true)),
        speaker: speaker,
      );
      a.onMessage([recStart, 16, 8, forAssistant]);
      a.onMessage([recDrop]);
      expect(speaker.stops, 2);
    });

    test('a new question or a drop stops the reading', () async {
      final voice = FakeVoice(const Headphones(true));
      final a = AssistantService(
        link,
        settings,
        FakeTranscriber(),
        agent: (_) => agent,
        voice: voice,
      );
      a.onMessage([recStart, 16, 8, forAssistant]);
      a.onMessage([recDrop]);
      expect(voice.stops, 2);
    });

    test('an answer that comes while the glasses are away waits for them, '
        'shown and read when they are back', () async {
      final voice = FakeVoice(
        const Headphones(false, why: "the phone's loudspeaker"),
      );
      final speaker = FakeSpeaker(link)..has = false;
      final a = AssistantService(
        link,
        settings,
        FakeTranscriber(),
        agent: (_) => agent,
        voice: voice,
        speaker: speaker,
      );
      agent.reply = 'It is 274.';
      voice.wav = wavTone(rate: 24000, ms: 500);
      link.state = LinkState.disconnected; // a slow agent: the link dropped
      await a.ask('What is 137 times 2?');
      expect(voice.made, isEmpty);
      link.sent.clear();

      link.state = LinkState.connected;
      speaker.has = true;
      for (final f in link.onConnected) {
        await f();
      }
      expect(link.sent.single.$1, appOpen);
      expect(link.sent.single.$2, endsWith('A|It is 274.'));
      expect(voice.made, [('It is 274.', settings.assistantLanguage)]);
      expect(speaker.played, hasLength(1));

      // once only, and not an answer since overtaken by a question
      link.sent.clear();
      for (final f in link.onConnected) {
        await f();
      }
      expect(link.sent, isEmpty);
      link.state = LinkState.disconnected;
      await a.ask('again');
      a.onMessage([recStart, 16, 8, forAssistant]);
      link.state = LinkState.connected;
      link.sent.clear();
      for (final f in link.onConnected) {
        await f();
      }
      expect(link.sent.where((s) => s.$1 == appOpen), isEmpty);
    });

    test(
      'a command that fails does not keep the answer from the glasses',
      () async {
        final failing = FailingLink();
        final a = AssistantService(
          failing,
          settings,
          FakeTranscriber(),
          agent: (_) => agent,
          voice: FakeVoice(const Headphones(true)),
        );
        agent.reply = '@notify Done\nIt is 274.';
        await a.ask('?');
        expect(failing.sent.last.$1, appOpen);
        expect(
          failing.sent.last.$2,
          contains('\nA|It is 274.\nC|@notify Done'),
        );
      },
    );

    test('a Recorder recording is not a question', () async {
      assistant.onMessage([recStart, 8, 8]);
      assistant.onMessage([audioEnd, 4]);
      await pumpEventQueue();
      expect(agent.asked, isEmpty);
      expect(assistant.state, AssistantState.idle);
    });

    test('the conversation goes on', () async {
      await assistant.ask('one');
      await assistant.ask('two');
      final messages = agent.asked.last.map((m) => m.role).toList();
      expect(messages, ['system', 'user', 'assistant', 'user']);
    });

    test('no agent set up: says where, on the glasses', () async {
      assistant = AssistantService(
        link,
        settings,
        FakeTranscriber(),
        agent: agentFrom,
      );
      await assistant.ask('hi');
      expect(
        last(appOpen),
        contains(
          '\nE|Set up the AI agent:\nE|monkey-glaz > More >\nE|Services',
        ),
      );
    });

    test('set takes only known settings and options', () async {
      await assistant.run(const [
        GlassesCommand('set', 'weather.city=Минск'),
        GlassesCommand('set', 'photo.quality=high'),
        GlassesCommand('set', 'photo.quality=ultra'),
        GlassesCommand('set', 'weather.nope=1'),
      ]);
      expect(settings.config('weather', 'city'), 'Минск');
      expect(settings.config('photo', 'quality'), 'HIGH');
      expect(settings.config('weather', 'nope'), isNull);
    });

    test('press uses the remote', () async {
      await assistant.run(const [
        GlassesCommand('press', 'back'),
        GlassesCommand('press', 'right'),
        GlassesCommand('open', 'nosuchapp'),
      ]);
      expect(link.sent.map((s) => s.$1), [input, input]);
    });
  });

  group('queries', () {
    late Settings settings;
    late SentLink link;
    late FakeAgent agent;
    late FakeQueries queries;
    late AssistantService assistant;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      settings = await Settings.load();
      link = SentLink();
      queries = FakeQueries();
      agent = FakeAgent('');
      assistant = AssistantService(
        link,
        settings,
        FakeTranscriber(),
        agent: (_) => agent,
        queries: queries,
      );
    });

    test('a query is answered, then the agent answers', () async {
      agent.replies = ['@photo', 'Вижу кота.'];
      await assistant.ask('Что я вижу?');

      expect(queries.ran, const [GlassesCommand('photo', '')]);
      final second = agent.asked[1];
      expect(second[second.length - 2].content, '@photo');
      expect(second.last.content, 'result of @photo');
      expect(second.last.images.single, [1, 3, 7]);
      // the tool call on the glasses too, while it runs and after
      expect(
        link.sent.where((s) => s.$1 == moduleCall).map((s) => s.$2),
        contains(
          'assistant\nt:1:3:1\nQ|Что я вижу?\n'
          'T|* Took a photo with the\nT|glasses ..',
        ),
      );
      expect(link.sent.last, (
        appOpen,
        'assistant\nt:0:4:1\nQ|Что я вижу?\n'
            'T|* Took a photo with the\nT|glasses\nA|Вижу кота.',
      ));
      expect(assistant.turns.single.queries, hasLength(1));

      // the conversation keeps no photos
      await assistant.ask('А сейчас?');
      expect(agent.asked.last.every((m) => m.images.isEmpty), isTrue);
      expect(agent.asked.last.map((m) => m.role), [
        'system',
        'user',
        'assistant',
        'user',
        'assistant',
        'user',
      ]);
    });

    test(
      'each query is a tool call of the turn, with what it brought',
      () async {
        agent.replies = ['@photo', 'Вижу кота.'];
        await assistant.ask('Что я вижу?');
        final call = assistant.turns.single.queries.single;
        expect(call.command, const GlassesCommand('photo', ''));
        expect(call.result, 'result of @photo (a photo)');
      },
    );

    test('an agent that keeps asking is cut short', () async {
      agent.reply = '@photos today';
      await assistant.ask('?');
      expect(agent.asked, hasLength(AssistantService.maxRounds + 1));
      expect(queries.ran, hasLength(AssistantService.maxRounds));
      // no answer to show or read: the glasses say so, not a blank chat
      expect(assistant.turns.single.error, 'the agent gave no answer');
      expect(link.sent.last.$1, appOpen);
      expect(link.sent.last.$2, endsWith('E|the agent gave no answer'));
    });

    test('the prompt offers queries only when allowed', () {
      expect(systemPrompt(settings), contains('@getphoto'));
      settings.agentFiles = false;
      expect(systemPrompt(settings), isNot(contains('@getphoto')));
    });
  });

  group('system prompt', () {
    late Settings settings;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      settings = await Settings.load();
    });

    test("glaz's own: the glasses, their width, every part filled in", () {
      final frame = systemPrompt(settings);
      expect(frame, startsWith('You are the voice assistant of monkey-glaz'));
      expect(frame, contains('Brilliant Labs Frame) show five lines of 26'));
      expect(frame, contains('@open <app>'));
      expect(frame, contains('@set <app>.<key>=<value>'));
      expect(frame, contains('@getphoto'));
      expect(frame, contains('The apps on the glasses:\n- '));
      expect(frame, isNot(contains('{')));
      final halo = systemPrompt(settings, model: GlassesModel.halo);
      expect(halo, contains('Brilliant Labs Halo) show three lines of 11'));
    });

    test("the user's own, its parts filled in, sent to the agent", () async {
      settings.assistantPrompt =
          'You are a pirate on {glasses}, {width} letters a line.\n'
          '{commands}{files}Apps:\n{apps}';
      final halo = systemPrompt(settings, model: GlassesModel.halo);
      expect(
        halo,
        startsWith(
          'You are a pirate on Brilliant Labs Halo, 11 letters a line.',
        ),
      );
      expect(halo, contains('@open <app>'));
      expect(halo, contains('@getphoto'));
      expect(halo, contains('Apps:\n- '));
      expect(halo, isNot(contains('The apps on the glasses')));
      expect(halo, isNot(contains('voice assistant of monkey-glaz')));

      final agent = FakeAgent('Arr.');
      final assistant = AssistantService(
        SentLink(),
        settings,
        FakeTranscriber(),
        agent: (_) => agent,
      );
      await assistant.ask('Who are you?');
      final system = agent.asked.single.first;
      expect(system.role, 'system');
      expect(system.content, startsWith('You are a pirate on Brilliant Labs'));
    });

    test('Control the glasses on: its commands though the prompt has none', () {
      settings.assistantPrompt = 'Be brief.';
      var prompt = systemPrompt(settings);
      expect(prompt, startsWith('Be brief.\n'));
      expect(prompt, contains('@open <app>'));
      expect(prompt, contains('The apps on the glasses:\n- '));
      expect(prompt, contains('@getphoto'));

      // off, a part left out stays out: the phone runs none of them
      settings
        ..agentCommands = false
        ..agentFiles = false;
      prompt = systemPrompt(settings);
      expect(prompt, 'Be brief.\n');

      // named, it says the agent may not
      settings.assistantPrompt = 'Be brief.\n{commands}';
      expect(
        systemPrompt(settings),
        contains('You cannot control the glasses'),
      );
      expect(systemPrompt(settings), isNot(contains('@open <app>')));
    });

    test('a part it does not know is left as typed', () {
      settings.assistantPrompt = 'Answer as {"json": true} and {nothing}.';
      expect(
        systemPrompt(settings),
        startsWith('Answer as {"json": true} and {nothing}.\n'),
      );
    });

    test("kept across restarts; reset is glaz's own again", () async {
      settings.assistantPrompt = 'Be brief.';
      final again = await Settings.load();
      expect(again.assistantPrompt, 'Be brief.');
      expect(systemPrompt(again), startsWith('Be brief.'));
      again.assistantPrompt = '';
      expect(
        systemPrompt(again),
        startsWith('You are the voice assistant of monkey-glaz'),
      );
    });
  });

  group('Glaz files', () {
    late Directory tmp;
    late Settings settings;
    late GlazFiles files;
    late RecordingStore recordings;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      settings = await Settings.load();
      tmp = await Directory.systemTemp.createTemp('glaz_files');
      final photos = PhotoService(
        FrameLink(),
        settings,
        PhotoStore(Directory('${tmp.path}/photos')),
      );
      final side = img.Image(width: 4, height: 2);
      await photos.store.saveSingle(
        withOrientation(img.encodeJpg(side)),
        DateTime(2026, 10, 17, 13, 7, 1, 137),
      );
      recordings = RecordingStore(Directory('${tmp.path}/rec'));
      final w = await recordings.begin(DateTime(2026, 10, 17, 9), 8000, 8);
      w.add(List.filled(8000, 0));
      await w.close();
      await transcriptOf(w.file).writeAsString('Купить молоко и хлеб');
      files = GlazFiles(
        FrameLink(),
        settings,
        photos,
        recordings,
        TranscriptService(recordings, settings, null),
      );
    });

    tearDown(() => tmp.delete(recursive: true));

    test('photos are listed, and one comes upright', () async {
      final list = await files.run(
        const GlassesCommand('photos', '2026-10-16'),
      );
      expect(list.text, contains('No photos'));
      final all = await files.run(const GlassesCommand('photos', '2026-10-17'));
      expect(all.text, contains('2026-10-17 13-07-01-137.jpg'));

      final got = await files.run(
        const GlassesCommand('getphoto', '2026-10-17 13-07-01-137.jpg'),
      );
      final photo = img.decodeJpg(got.images.single)!;
      expect((photo.width, photo.height), (2, 4));
    });

    test('recordings with their transcripts', () async {
      final list = await files.run(const GlassesCommand('recordings', ''));
      expect(list.text, contains('2026-10-17 09-00-00.wav'));
      expect(list.text, contains('1 s'));
      expect(list.text, contains('"Купить молоко и хлеб"'));
      final t = await files.run(
        const GlassesCommand('transcript', '2026-10-17 09-00-00.wav'),
      );
      expect(t.text, endsWith('Купить молоко и хлеб'));
    });

    test('nothing without the permission', () async {
      settings.agentFiles = false;
      final r = await files.run(const GlassesCommand('photos', ''));
      expect(r.text, startsWith('Not allowed'));
    });

    test('no photo from glasses that are not there', () async {
      final r = await files.run(const GlassesCommand('photo', ''));
      expect(r.text, 'The glasses are not connected.');
    });
  });

  group('chat completions', () {
    test('endpoint with or without /v1', () {
      expect(
        ChatCompletionsAgent.endpoint('http://h.ts.net:8642/').toString(),
        'http://h.ts.net:8642/v1/chat/completions',
      );
      expect(
        ChatCompletionsAgent.endpoint('https://h.ts.net/v1').toString(),
        'https://h.ts.net/v1/chat/completions',
      );
    });

    test('sends the key and model, reads the answer', () async {
      late http.Request seen;
      final agent = ChatCompletionsAgent(
        url: 'https://h.ts.net',
        key: 'k137',
        model: 'hermes-agent',
        client: MockClient((r) async {
          seen = r;
          return http.Response(
            jsonEncode({
              'choices': [
                {
                  'message': {'role': 'assistant', 'content': ' Привет '},
                },
              ],
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }),
      );
      expect(await agent.ask(const [AgentMessage('user', 'hi')]), 'Привет');
      expect(seen.headers['Authorization'], 'Bearer k137');
      expect(jsonDecode(seen.body)['model'], 'hermes-agent');
    });

    test('photos go as data URLs', () {
      final json = AgentMessage(
        'user',
        'look',
        images: [
          Uint8List.fromList([1, 3, 7]),
        ],
      ).toJson();
      expect(json['content'], [
        {'type': 'text', 'text': 'look'},
        {
          'type': 'image_url',
          'image_url': {'url': 'data:image/jpeg;base64,AQMH'},
        },
      ]);
    });

    test('a refused key says so', () async {
      final agent = ChatCompletionsAgent(
        url: 'https://h.ts.net',
        key: 'bad',
        model: 'm',
        client: MockClient((_) async => http.Response('no', 401)),
      );
      expect(
        agent.ask(const []),
        throwsA(
          isA<AgentError>().having(
            (e) => e.message,
            'message',
            contains('refused'),
          ),
        ),
      );
    });
  });

  // A server of one's own on the phone or the LAN, as the Self-hosted
  // preset asks it: AI Edge Gallery's local API servers (Gemma through
  // LiteRT-LM), Ollama, LM Studio, llama.cpp. Each answers in its own way;
  // every way reaches the glasses' screen and the voice.
  group('servers of one\'s own', () {
    late HttpServer server;
    late Settings settings;
    late SentLink link;
    late FakeVoice voice;
    late AssistantService assistant;
    var body = '';
    var type = 'application/json';
    final asked = <Map>[];

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      settings = await Settings.load();
      link = SentLink();
      voice = FakeVoice(const Headphones(true, name: 'Halo AC'));
      asked.clear();
      type = 'application/json';
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((r) async {
        asked.add(jsonDecode(await utf8.decodeStream(r)) as Map);
        r.response.headers.contentType = ContentType.parse(
          '$type; charset=utf-8',
        );
        r.response.write(body);
        await r.response.close();
      });
      assistant = AssistantService(
        link,
        settings,
        FakeTranscriber(),
        agent: (_) => ChatCompletionsAgent(
          url: 'http://127.0.0.1:${server.port}',
          key: '',
          model: 'Gemma-4-E2B-it',
        ),
        voice: voice,
      );
    });
    tearDown(() => server.close(force: true));

    String completion(Map<String, Object?> message, {String finish = 'stop'}) =>
        jsonEncode({
          'id': 'chatcmpl-8f4e2a1b',
          'object': 'chat.completion',
          'model': 'Gemma-4-E2B-it',
          'choices': [
            {
              'index': 0,
              'message': {'role': 'assistant', ...message},
              'finish_reason': finish,
            },
          ],
          'usage': {'prompt_tokens': 24, 'completion_tokens': 18},
        });

    String streamed(List<Map<String, Object?>> deltas) => [
      for (final d in [
        {'role': 'assistant'},
        ...deltas,
      ])
        'data: ${jsonEncode({
          'object': 'chat.completion.chunk',
          'choices': [
            {'index': 0, 'delta': d, 'finish_reason': null},
          ],
        })}\n\n',
      'data: ${jsonEncode({
        'choices': [
          {'index': 0, 'delta': {}, 'finish_reason': 'stop'},
        ],
      })}\n\n',
      'data: [DONE]\n\n',
    ].join();

    Future<String> answered() async {
      await assistant.ask('What is 137 times 2?');
      expect(link.sent.last.$1, appOpen);
      return link.sent.last.$2;
    }

    test('AI Edge Gallery: the answer, its reasoning apart', () async {
      body = completion({
        'content': 'It is 274.',
        'reasoning_content': 'The user wants 137 times 2...',
      });
      expect(
        await answered(),
        endsWith('Q|What is 137 times 2?\nA|It is 274.'),
      );
      expect(voice.said.single.$1, 'It is 274.');
      expect(asked.single['model'], 'Gemma-4-E2B-it');
      expect(asked.single.containsKey('stream'), isFalse);
    });

    test('streamed though not asked, as Ollama and LM Studio stream', () async {
      type = 'text/event-stream';
      body = streamed([
        {'reasoning': 'Multiply.'},
        {'content': 'It is '},
        {'content': '274.'},
      ]);
      expect(await answered(), endsWith('A|It is 274.'));
      expect(voice.said.single.$1, 'It is 274.');
    });

    test('<think> in the text is not shown nor read', () async {
      body = completion({
        'content':
            '<think>\nOkay, the user asks 137 times 2.\n</think>\n\n'
            'It is 274.<end_of_turn>',
      });
      expect(
        await answered(),
        endsWith('Q|What is 137 times 2?\nA|It is 274.'),
      );
      expect(voice.said.single.$1, 'It is 274.');
    });

    test('the end of a <think> the template opened', () async {
      body = completion({
        'content': 'Okay, 137 times 2.\n</think>\nIt is 274.',
      });
      expect(
        await answered(),
        endsWith('Q|What is 137 times 2?\nA|It is 274.'),
      );
    });

    test('content as parts', () async {
      body = completion({
        'content': [
          {'type': 'text', 'text': 'It is 274.'},
        ],
      });
      expect(await answered(), endsWith('A|It is 274.'));
    });

    test(
      'only reasoning, out of tokens: the glasses say what to change',
      () async {
        body = completion({
          'content': '',
          'reasoning_content': 'Let me think about 137 times 2 carefully',
        }, finish: 'length');
        final sent = await answered();
        expect(sent, contains('E|the model ran out of'));
        expect(assistant.turns.single.error, contains('turn thinking off'));
        expect(voice.said, isEmpty);
      },
    );

    test('an empty answer is said to be one, not a blank chat', () async {
      body = completion({'content': '  '});
      expect(await answered(), endsWith('E|the agent answered nothing'));
    });

    test('an error mid-stream is shown', () async {
      type = 'text/event-stream';
      body =
          'data: {"error":{"message":"inference failed"}}\n\n'
          'data: [DONE]\n\n';
      expect(await answered(), endsWith('E|agent error: inference\nE|failed'));
    });
  });

  group('chats', () {
    late Settings settings;
    late Directory dir;
    late FakeAgent agent;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      settings = await Settings.load();
      dir = Directory.systemTemp.createTempSync('glaz_chats');
      agent = FakeAgent('Сорок два.');
    });
    tearDown(() => dir.deleteSync(recursive: true));

    AssistantService service() => AssistantService(
      SentLink(),
      settings,
      FakeTranscriber(),
      agent: (_) => agent,
      queries: FakeQueries(),
      dir: dir,
    );

    test('kept on the phone and read back', () async {
      agent.replies = ['@transcript 137', 'Встреча в 137.'];
      final a = service();
      await a.ask('Где встреча?');
      await a.saved;

      final b = service();
      await b.load();
      final chat = b.chats.single;
      expect(chat.title, 'Где встреча?');
      expect(chat.turns.single.answer, 'Встреча в 137.');
      expect(
        chat.turns.single.queries.single.command,
        const GlassesCommand('transcript', '137'),
      );
      expect(chat.history.map((m) => m.role), [
        'user',
        'assistant',
        'user',
        'assistant',
      ]);
    });

    test('a chat picked again goes on, its history sent', () async {
      final a = service();
      await a.ask('Первый?');
      a.newChat();
      await a.ask('Второй?');
      expect(a.chats, hasLength(2));

      final first = a.chats.last;
      await a.ask('И ещё?', chat: first);
      expect(agent.asked.last.map((m) => m.content).skip(1), [
        'Первый?',
        'Сорок два.',
        'И ещё?',
      ]);
      expect(a.chats.first, first);
      expect(first.turns, hasLength(2));
      await a.saved;
    });

    test('removed for good', () async {
      final a = service();
      await a.ask('?');
      a.remove(a.chats.single);
      await a.saved;
      expect(a.current, isNull);
      final b = service();
      await b.load();
      expect(b.chats, isEmpty);
    });

    test('listed on the glasses, and picked there', () async {
      final link = SentLink();
      final a = AssistantService(
        link,
        settings,
        FakeTranscriber(),
        agent: (_) => agent,
      );
      await a.ask('Первый вопрос');
      a.newChat();
      await a.ask('Второй | вопрос');

      a.onMessage([assist, 1, 0, 0]);
      final second = a.chats.first, first = a.chats.last;
      expect(link.sent.last, (
        moduleCall,
        'assistant\nc:${second.id}\n${second.id}|Второй вопрос'
            '\n${first.id}|Первый вопрос',
      ));

      a.onMessage([assist, 2, 0, first.id]);
      expect(a.current, first);
      expect(
        link.sent.last.$2,
        'assistant\nt:0:2:1\nQ|Первый вопрос\nA|Сорок два.',
      );

      a.onMessage([assist, 3, 0, 0]);
      expect(a.current, isNull);
    });

    test('a long chat goes to the glasses four lines at a time', () async {
      final a = AssistantService(
        SentLink(),
        settings,
        FakeTranscriber(),
        agent: (_) => agent,
      );
      agent.reply = 'слово ' * 40;
      for (var i = 0; i < 137; i++) {
        await a.ask('Вопрос $i');
      }
      final all = a.glassesLines(a.current!);
      final out = a.onGlasses(a.current!);
      // a screen's worth, of Cyrillic: a few hundred bytes at most
      expect(utf8.encode(out).length, lessThanOrEqualTo(300));
      expect(out, startsWith('t:0:${all.length}:${all.length - 3}\n'));
      expect(out.split('\n').skip(1), all.skip(all.length - 4));
      expect(all, contains('Q|Вопрос 0'));

      final first = a.onGlasses(a.current!, from: 1);
      expect(first, startsWith('t:0:${all.length}:1\nQ|Вопрос 0\n'));
      expect(first.split('\n'), hasLength(5));
      // past the end: the newest
      expect(a.onGlasses(a.current!, from: 9999), out);
    });

    test('on Halo: the chat wrapped to its rows', () async {
      final link = SentLink()..name = 'Halo 3C';
      final a = AssistantService(
        link,
        settings,
        FakeTranscriber(),
        agent: (_) => agent,
      );
      agent.reply = 'Forty two, as everyone knows by now.';
      await a.ask('What is six times seven');
      final all = a.glassesLines(a.current!);
      expect(all, [
        'Q|What is six',
        'Q|times seven',
        'A|Forty two,',
        'A|as everyone',
        'A|knows by',
        'A|now.',
      ]);
      // four lines, as for Frame: Halo shows the last three
      final out = a.onGlasses(a.current!);
      expect(out, startsWith('t:0:6:3\n'));
      expect(out.split('\n'), hasLength(5));
    });

    test(
      'a new answer longer than the screen is sent from its start',
      () async {
        final link = SentLink();
        final a = AssistantService(
          link,
          settings,
          FakeTranscriber(),
          agent: (_) => agent,
        );
        agent.reply = 'слово ' * 40; // six lines of 26
        await a.ask('Вопрос');
        final n = a.glassesLines(a.current!).length;
        // the answer on screen: from its first line, line 2, to be read on
        expect(link.sent.last.$2, startsWith('assistant\nt:0:$n:2:2\nA|'));
        // asked for again, the glasses' own window: no <read>
        a.onMessage([assist, 4, 0, 0, 0, 0]);
        expect(link.sent.last.$2, startsWith('assistant\nt:0:$n:${n - 3}\n'));
        // a short answer fits the screen: the newest lines, no <read>
        agent.reply = 'Да.';
        await a.ask('Ещё');
        final m = a.glassesLines(a.current!).length;
        expect(link.sent.last.$2, startsWith('assistant\nt:0:$m:${m - 3}\n'));
      },
    );

    test('the glasses ask for a window, and keep it as it changes', () async {
      final link = SentLink();
      final a = AssistantService(
        link,
        settings,
        FakeTranscriber(),
        agent: (_) => agent,
      );
      for (var i = 0; i < 4; i++) {
        await a.ask('Вопрос $i');
      }
      a.onMessage([assist, 4, 0, 0, 0, 2]);
      final n = a.glassesLines(a.current!).length;
      expect(link.sent.last, (
        moduleCall,
        'assistant\nt:0:$n:2\nA|Сорок два.\nQ|Вопрос 1'
            '\nA|Сорок два.\nQ|Вопрос 2',
      ));
      // a question asked: thinking, the same view
      final asking = a.ask('Вопрос 4');
      final mine = link.sent.lastWhere((m) => m.$2.contains('t:1:'));
      expect(mine.$2, startsWith('assistant\nt:1:${n + 1}:2\n'));
      await asking;
      // the answer put on screen: the newest lines
      expect(
        link.sent.last.$2,
        startsWith('assistant\nt:0:${n + 2}:${n - 1}\n'),
      );
    });
  });
}
