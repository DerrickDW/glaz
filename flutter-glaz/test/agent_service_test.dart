import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:glaz/screens/agent_screen.dart';
import 'package:glaz/services/agent.dart';
import 'package:glaz/services/agent_history.dart';
import 'package:glaz/services/agent_providers.dart';
import 'package:glaz/services/service_list.dart';
import 'package:glaz/settings.dart';

/// The AI agent service: one agent, set in monkey-glaz > More > Services, which
/// Assistant and Factchecker both ask.
void main() {
  late Settings settings;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    settings = await Settings.load();
  });

  test('one service for both apps, on by default', () {
    final ids = [for (final s in services) s.id];
    expect(ids, contains('agent'));
    // Assistant and Factchecker have no switches of their own
    expect(ids, isNot(contains('assistant')));
    expect(ids, isNot(contains('factcheck')));
    expect(settings.serviceOn('agent'), isTrue);
  });

  test('no server: no agent, and the glasses are told where to set one', () {
    expect(agentFrom(settings), isNull);
    expect(
      noAgent(settings),
      'Set up the AI agent: monkey-glaz > More > Services',
    );
  });

  test('set up: the agent at that server, with that key and model', () {
    settings
      ..agentUrl = 'https://hermes.tail1234.ts.net'
      ..agentKey = 'k137'
      ..agentModel = 'hermes-agent';
    final agent = agentFrom(settings);
    expect(agent, isA<ChatCompletionsAgent>());
    agent as ChatCompletionsAgent;
    expect(agent.url, 'https://hermes.tail1234.ts.net');
    expect(agent.key, 'k137');
    expect(agent.model, 'hermes-agent');
  });

  test('switched off: no agent, though it is set up', () {
    settings
      ..agentUrl = 'https://hermes.tail1234.ts.net'
      ..setService('agent', false);
    expect(agentFrom(settings), isNull);
    expect(
      noAgent(settings),
      'The AI agent is off: monkey-glaz > More > Services',
    );
  });

  group('providers', () {
    test('self-hosted first and the default; every one listed once', () {
      expect(settings.agentProvider, 'local');
      expect(
        [for (final p in agentProviders) p.id],
        [
          'local',
          'openai',
          'openrouter',
          'gemini',
          'anthropic',
          'deepseek',
          'custom',
        ],
      );
      expect(agentProviderOf('nonsense').id, 'local');
    });

    test('each preset fills the server and the model', () {
      String url(String id) => agentProviderOf(id).url;
      String model(String id) => agentProviderOf(id).model;
      expect(url('openai'), 'https://api.openai.com/v1');
      expect(url('openrouter'), 'https://openrouter.ai/api/v1');
      expect(
        url('gemini'),
        'https://generativelanguage.googleapis.com/v1beta/openai',
      );
      expect(url('anthropic'), 'https://api.anthropic.com');
      expect(url('deepseek'), 'https://api.deepseek.com');
      // deepseek-chat and deepseek-reasoner are retired names
      expect(model('deepseek'), 'deepseek-flash');
      // a retired Gemini model is a 404 for new keys; see the deprecations
      // page before changing it
      expect(model('gemini'), 'gemini-helium');
      expect(url('local'), isEmpty);
      expect(url('custom'), isEmpty);
      expect(model('local'), 'hermes-agent');
      for (final id in ['openai', 'openrouter', 'gemini', 'anthropic']) {
        expect(model(id), isNotEmpty, reason: id);
      }
      expect(agentProviderOf('anthropic').api, AgentApi.anthropic);
      expect(
        [
          for (final p in agentProviders)
            if (p.api == AgentApi.anthropic) p.id,
        ],
        ['anthropic'],
      );
    });

    test('a preset asks its own server and model until others are typed', () {
      settings
        ..agentProvider = 'openrouter'
        ..agentKey = 'sk-or';
      expect(settings.agentUrl, 'https://openrouter.ai/api/v1');
      expect(settings.agentModel, 'openai/gpt-4o-mini');
      expect(settings.agentTyped('url'), isEmpty);
      settings.agentModel = 'anthropic/claude-sonnet-4.5';
      expect(settings.agentModel, 'anthropic/claude-sonnet-4.5');
      settings.agentModel = '';
      expect(settings.agentModel, 'openai/gpt-4o-mini');
    });

    test('server, key and model kept for each provider apart', () {
      settings
        ..agentUrl = 'http://192.168.1.20:11434'
        ..agentKey = ''
        ..agentModel = 'llama3.2-vision'
        ..agentProvider = 'openai'
        ..agentKey = 'sk-openai';
      expect(settings.agentUrl, 'https://api.openai.com/v1');
      expect(settings.agentModel, 'gpt-4o-mini');
      settings.agentProvider = 'anthropic';
      expect(settings.agentKey, isEmpty, reason: "not OpenAI's key");
      settings.agentProvider = 'local';
      expect(settings.agentUrl, 'http://192.168.1.20:11434');
      expect(settings.agentModel, 'llama3.2-vision');
      settings.agentProvider = 'openai';
      expect(settings.agentKey, 'sk-openai');
    });

    test('the self-hosted server set before there were providers', () async {
      SharedPreferences.setMockInitialValues({
        'agent.url': 'https://hermes.tail1234.ts.net',
        'agent.key': 'k137',
        'agent.model': 'hermes-agent',
      });
      final old = await Settings.load();
      expect(old.agentProvider, 'local');
      expect(old.agentUrl, 'https://hermes.tail1234.ts.net');
      expect(old.agentKey, 'k137');
      expect(agentFrom(old), isA<ChatCompletionsAgent>());
    });

    test('the provider picks the API', () {
      for (final id in ['openai', 'openrouter', 'gemini', 'deepseek']) {
        settings.agentProvider = id;
        final agent = agentFrom(settings);
        expect(agent, isA<ChatCompletionsAgent>(), reason: id);
        expect((agent as ChatCompletionsAgent).url, agentProviderOf(id).url);
      }
      settings
        ..agentProvider = 'anthropic'
        ..agentKey = 'sk-ant';
      final agent = agentFrom(settings);
      expect(agent, isA<AnthropicAgent>());
      agent as AnthropicAgent;
      expect(agent.key, 'sk-ant');
      expect(agent.model, 'claude-sonnet-4-5');
      settings.agentProvider = 'custom';
      expect(agentFrom(settings), isNull, reason: 'no server yet');
    });

    test('endpoints: host only, an API base, or the endpoint itself', () {
      expect(
        ChatCompletionsAgent.endpoint(
          'https://generativelanguage.googleapis.com/v1beta/openai/',
        ).toString(),
        'https://generativelanguage.googleapis.com/v1beta/openai/chat/completions',
      );
      expect(
        ChatCompletionsAgent.endpoint('https://openrouter.ai/api/v1')
            .toString(),
        'https://openrouter.ai/api/v1/chat/completions',
      );
      expect(
        ChatCompletionsAgent.endpoint(
          'http://localhost:1234/v1/chat/completions',
        ).toString(),
        'http://localhost:1234/v1/chat/completions',
      );
      expect(
        AnthropicAgent.endpoint('https://api.anthropic.com').toString(),
        'https://api.anthropic.com/v1/messages',
      );
      expect(
        AnthropicAgent.endpoint('https://api.anthropic.com/v1/').toString(),
        'https://api.anthropic.com/v1/messages',
      );
    });
  });

  group('headers and extra body', () {
    late http.Request seen;
    var calls = 0;
    final ok = MockClient((r) async {
      seen = r;
      calls++;
      return http.Response(
        jsonEncode({
          'choices': [
            {
              'message': {'role': 'assistant', 'content': 'Hi'},
            },
          ],
          'content': [
            {'type': 'text', 'text': 'Hi'},
          ],
        }),
        200,
      );
    });

    setUp(() => calls = 0);

    test('chat completions: the headers sent, the body merged', () async {
      final agent = ChatCompletionsAgent(
        url: 'https://api.deepseek.com',
        key: 'sk-ds',
        model: 'deepseek-flash',
        extraHeaders: const [
          ('X-Search', 'on'),
          ('authorization', 'Bearer proxy'),
          ('', 'left out'),
        ],
        extraBody:
            '{"temperature": 0.3, "model": "deepseek-v4-pro", '
            '"thinking": {"type": "disabled"}}',
        client: ok,
      );
      await agent.ask(const [
        AgentMessage('system', 'glaz'),
        AgentMessage('user', 'hi'),
      ]);
      expect(
        seen.url.toString(),
        'https://api.deepseek.com/v1/chat/completions',
      );
      expect(seen.headers['x-search'], 'on');
      // the user's over the API's own, whatever the case
      expect(seen.headers['Authorization'], 'Bearer proxy');
      expect(seen.headers['Content-Type'], startsWith('application/json'));
      expect(jsonDecode(seen.body), {
        'model': 'deepseek-v4-pro',
        'messages': [
          {'role': 'system', 'content': 'glaz'},
          {'role': 'user', 'content': 'hi'},
        ],
        'temperature': 0.3,
        'thinking': {'type': 'disabled'},
      });
    });

    test('Anthropic: the headers sent, the body merged', () async {
      final agent = AnthropicAgent(
        url: 'https://api.anthropic.com',
        key: 'sk-ant',
        model: 'claude-sonnet-4-5',
        extraHeaders: const [('anthropic-beta', 'web-search-2025-03-05')],
        extraBody: '{"max_tokens": 512, "temperature": 0}',
        client: ok,
      );
      expect(
        await agent.ask(const [
          AgentMessage('system', 'glaz'),
          AgentMessage('user', 'hi'),
        ]),
        'Hi',
      );
      expect(seen.headers['anthropic-beta'], 'web-search-2025-03-05');
      expect(seen.headers['x-api-key'], 'sk-ant');
      expect(jsonDecode(seen.body), {
        'model': 'claude-sonnet-4-5',
        'max_tokens': 512,
        'system': 'glaz',
        'messages': [
          {'role': 'user', 'content': 'hi'},
        ],
        'temperature': 0,
      });
    });

    test(
      'the conversation, the system prompt and stream stay the phone\'s',
      () {
        expect(
          withExtraBody(
            {'model': 'm', 'messages': [], 'system': 'glaz'},
            {'messages': 'x', 'system': 'y', 'stream': true, 'top_p': 1},
          ),
          {'model': 'm', 'messages': [], 'system': 'glaz', 'top_p': 1},
        );
        expect(agentBodyOf('').error, isNull);
        expect(agentBodyOf('  ').body, isEmpty);
        expect(agentBodyOf('{"a": 1}').body, {'a': 1});
        expect(agentBodyOf('[1]').error, startsWith('not a JSON object'));
        expect(agentBodyOf('{"a": ').error, startsWith('not JSON'));
        expect(agentBodyOf('{"messages": []}').error, contains('messages'));
      },
    );

    test('a broken body or header: an error, and nothing sent', () async {
      for (final agent in [
        ChatCompletionsAgent(
          url: 'https://api.deepseek.com',
          key: 'k',
          model: 'm',
          extraBody: '{"temperature": ',
          client: ok,
        ),
        AnthropicAgent(
          url: 'https://api.anthropic.com',
          key: 'k',
          model: 'm',
          extraHeaders: const [('X Bad', 'v')],
          client: ok,
        ),
        ChatCompletionsAgent(
          url: 'https://api.deepseek.com',
          key: 'k',
          model: 'm',
          extraHeaders: const [('X-Ok', 'line\nbreak')],
          client: ok,
        ),
      ]) {
        await expectLater(
          agent.ask(const [AgentMessage('user', 'q')]),
          throwsA(
            isA<AgentError>().having(
              (e) => e.message,
              'message',
              endsWith('fix it in monkey-glaz > More > Services, AI agent'),
            ),
          ),
        );
      }
      expect(calls, 0);
      expect(agentHeaderError('X-Search', 'on'), isNull);
      expect(agentHeaderError('', 'anything'), isNull);
    });

    test('kept for each provider apart, across restarts', () async {
      settings
        ..agentProvider = 'deepseek'
        ..agentKey = 'sk-ds'
        ..agentHeaders = const [('X-Search', 'on')]
        ..agentBody = ' {"temperature": 0.3} ';
      expect(settings.agentHeaders, [('X-Search', 'on')]);
      expect(settings.agentBody, '{"temperature": 0.3}');
      settings.agentProvider = 'openai';
      expect(settings.agentHeaders, isEmpty, reason: "not DeepSeek's");
      expect(settings.agentBody, isEmpty);

      final again = await Settings.load();
      again.agentProvider = 'deepseek';
      expect(again.agentHeaders, [('X-Search', 'on')]);
      expect(again.agentBody, '{"temperature": 0.3}');
      final agent = agentFrom(again)! as ChatCompletionsAgent;
      expect(agent.extraHeaders, [('X-Search', 'on')]);
      expect(agent.extraBody, '{"temperature": 0.3}');

      again.agentHeaders = const [];
      expect(again.agentTyped('headers'), isEmpty);
      expect(agentHeadersOf('not json'), isEmpty);
    });
  });

  group('plain http', () {
    test('on the phone, the LAN and the tailnet', () {
      for (final host in [
        'localhost',
        '127.0.0.1',
        '10.0.2.2',
        '172.16.0.5',
        '172.31.255.1',
        '192.168.1.20',
        '169.254.10.1',
        '100.101.102.103',
        'hermes.tail1234.ts.net',
        'ollama.local',
        'nas.lan',
        'box.home.arpa',
        'ollama',
        '::1',
        'fd7a:115c:a1e0::1',
        'fe80::1',
      ]) {
        expect(plainHttpAllowed(host), isTrue, reason: host);
      }
    });

    test('not on the Internet', () {
      for (final host in [
        'api.openai.com',
        'example.com',
        '8.8.8.8',
        '172.32.0.1',
        '100.128.0.1',
        '192.169.1.1',
        'ts.net.example.com',
        '2001:4860:4860::8888',
        '',
      ]) {
        expect(plainHttpAllowed(host), isFalse, reason: host);
      }
    });

    test('the agent refuses plain http to the Internet, sends nothing', () {
      var sent = false;
      final agent = ChatCompletionsAgent(
        url: 'http://api.example.com',
        key: 'k',
        model: 'm',
        client: MockClient((_) async {
          sent = true;
          return http.Response('{}', 200);
        }),
      );
      expect(
        agent.ask(const [AgentMessage('user', 'q')]),
        throwsA(
          isA<AgentError>().having(
            (e) => e.message,
            'message',
            contains('https://'),
          ),
        ),
      );
      expect(sent, isFalse);
    });
  });

  group('anthropic', () {
    late http.Request seen;
    AnthropicAgent agent({String reply = 'Сорок два.', int status = 200}) =>
        AnthropicAgent(
          url: 'https://api.anthropic.com',
          key: 'sk-ant-137',
          model: 'claude-sonnet-4-5',
          client: MockClient((r) async {
            seen = r;
            return http.Response(
              status == 200
                  ? jsonEncode({
                      'type': 'message',
                      'role': 'assistant',
                      'content': [
                        {'type': 'text', 'text': ' $reply '},
                      ],
                    })
                  : jsonEncode({
                      'type': 'error',
                      'error': {
                        'type': 'not_found_error',
                        'message': 'model: claude-nonsense',
                      },
                    }),
              status,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }),
        );

    test('the Messages API: x-api-key, version, model, max_tokens', () async {
      expect(
        await agent().ask(const [AgentMessage('user', 'hi')]),
        'Сорок два.',
      );
      expect(seen.method, 'POST');
      expect(seen.url.toString(), 'https://api.anthropic.com/v1/messages');
      expect(seen.headers['x-api-key'], 'sk-ant-137');
      expect(seen.headers['anthropic-version'], '2023-06-01');
      expect(seen.headers.containsKey('Authorization'), isFalse);
      expect(seen.headers['Content-Type'], startsWith('application/json'));
      expect(jsonDecode(seen.body), {
        'model': 'claude-sonnet-4-5',
        'max_tokens': AnthropicAgent.maxTokens,
        'messages': [
          {'role': 'user', 'content': 'hi'},
        ],
      });
    });

    test('the system prompt apart; photos as base64 image blocks', () {
      final body = agent().request([
        const AgentMessage('system', 'You are on glasses.'),
        const AgentMessage('user', 'What is 137 + 1?'),
        const AgentMessage('assistant', '[photo]'),
        AgentMessage(
          'user',
          'The photo:',
          images: [
            Uint8List.fromList([1, 3, 7]),
          ],
        ),
      ]);
      expect(body['system'], 'You are on glasses.');
      expect(body['messages'], [
        {'role': 'user', 'content': 'What is 137 + 1?'},
        {'role': 'assistant', 'content': '[photo]'},
        {
          'role': 'user',
          'content': [
            {
              'type': 'image',
              'source': {
                'type': 'base64',
                'media_type': 'image/jpeg',
                'data': 'AQMH',
              },
            },
            {'type': 'text', 'text': 'The photo:'},
          ],
        },
      ]);
    });

    test('two of the same role in a row become one turn', () {
      final body = agent().request(const [
        AgentMessage('user', 'one'),
        AgentMessage('user', 'two'),
        AgentMessage('assistant', 'three'),
      ]);
      expect(body.containsKey('system'), isFalse);
      expect(body['messages'], [
        {
          'role': 'user',
          'content': [
            {'type': 'text', 'text': 'one'},
            {'type': 'text', 'text': 'two'},
          ],
        },
        {'role': 'assistant', 'content': 'three'},
      ]);
    });

    test('a refused key, and what the API says went wrong', () async {
      await expectLater(
        agent(status: 401).ask(const [AgentMessage('user', 'q')]),
        throwsA(
          isA<AgentError>().having(
            (e) => e.message,
            'message',
            'the agent refused the key (401)',
          ),
        ),
      );
      await expectLater(
        agent(status: 404).ask(const [AgentMessage('user', 'q')]),
        throwsA(
          isA<AgentError>().having(
            (e) => e.message,
            'message',
            'agent error 404: model: claude-nonsense',
          ),
        ),
      );
    });
  });

  group('gemini', () {
    late http.Request seen;
    ChatCompletionsAgent agent(Settings s, http.Response reply) =>
        ChatCompletionsAgent(
          url: s.agentUrl,
          key: s.agentKey,
          model: s.agentModel,
          client: MockClient((r) async {
            seen = r;
            return reply;
          }),
        );

    setUp(() {
      settings
        ..agentProvider = 'gemini'
        ..agentKey = 'AIza137';
    });

    test('the preset: OpenAI endpoint, Bearer key, its model', () async {
      final a = agent(
        settings,
        http.Response(
          jsonEncode({
            'choices': [
              {
                'message': {'role': 'assistant', 'content': 'Hi'},
              },
            ],
          }),
          200,
        ),
      );
      expect(await a.ask(const [AgentMessage('user', 'hi')]), 'Hi');
      expect(
        seen.url.toString(),
        'https://generativelanguage.googleapis.com/v1beta/openai/chat/completions',
      );
      expect(seen.url.queryParameters, isEmpty, reason: 'no ?key=');
      expect(seen.headers['Authorization'], 'Bearer AIza137');
      expect(jsonDecode(seen.body)['model'], 'gemini-helium');
    });

    test('another model typed: that one asked', () async {
      settings.agentModel = 'gemini-3.5-flash-lite';
      final a = agent(settings, http.Response('{"choices": []}', 400));
      await expectLater(
        a.ask(const [AgentMessage('user', 'q')]),
        throwsA(isA<AgentError>()),
      );
      expect(jsonDecode(seen.body)['model'], 'gemini-3.5-flash-lite');
    });

    test("Google's errors come in a list: what it says is shown", () async {
      final a = agent(
        settings,
        http.Response(
          jsonEncode([
            {
              'error': {
                'code': 404,
                'message':
                    'models/gemini-2.5-flash is no longer available '
                    'to new users',
                'status': 'NOT_FOUND',
              },
            },
          ]),
          404,
        ),
      );
      await expectLater(
        a.ask(const [AgentMessage('user', 'q')]),
        throwsA(
          isA<AgentError>().having(
            (e) => e.message,
            'message',
            'agent error 404: models/gemini-2.5-flash is no longer available '
                'to new users',
          ),
        ),
      );
    });

    test('a 404 that says nothing: where to look', () async {
      settings.agentUrl = 'https://generativelanguage.googleapis.com/v1/openai';
      final a = agent(settings, http.Response('', 404));
      await expectLater(
        a.ask(const [AgentMessage('user', 'q')]),
        throwsA(
          isA<AgentError>().having(
            (e) => e.message,
            'message',
            'agent error 404: check Server and Model',
          ),
        ),
      );
    });
  });

  group('history', () {
    ChatCompletionsAgent agent(AgentHistory h, http.Client client) =>
        ChatCompletionsAgent(
          url: 'https://hermes.tail1234.ts.net',
          key: 'k',
          model: 'hermes-agent',
          who: 'Factchecker',
          history: h,
          client: client,
        );

    final answers = MockClient(
      (_) async => http.Response(
        jsonEncode({
          'choices': [
            {
              'message': {'content': 'Minsk has a metro: 137 stations? No.'},
            },
          ],
        }),
        200,
      ),
    );

    test('each request: who, what, the answer, how long', () async {
      final h = AgentHistory();
      await agent(h, answers).ask([
        const AgentMessage('system', 'prompt'),
        const AgentMessage('user', 'В Минске нет метро'),
      ]);
      final c = h.calls.single;
      expect(c.who, 'Factchecker');
      expect(c.asked, 'В Минске нет метро');
      expect(c.answer, startsWith('Minsk has a metro'));
      expect(c.error, isNull);
      expect(c.done, isTrue);
    });

    test('what went wrong is kept too', () async {
      final h = AgentHistory();
      final refused = MockClient((_) async => http.Response('', 401));
      await expectLater(
        agent(h, refused).ask([const AgentMessage('user', 'q')]),
        throwsA(isA<AgentError>()),
      );
      expect(h.calls.single.error, 'the agent refused the key (401)');
    });

    test('newest first, the newest 50, long text cut', () async {
      final h = AgentHistory();
      for (var i = 0; i < 55; i++) {
        h.end(h.start('Assistant', 'q$i ${'x' * 400}'), answer: 'a');
      }
      expect(h.calls, hasLength(AgentHistory.kept));
      expect(h.calls.first.asked, startsWith('q54'));
      expect(h.calls.first.asked.length, AgentHistory.textMax);
    });

    test(
      'kept on the phone; one waited for when the app went is ended',
      () async {
        final dir = Directory.systemTemp.createTempSync('glaz_agent');
        addTearDown(() => dir.deleteSync(recursive: true));
        final file = File('${dir.path}/agent_history.json');
        final h = AgentHistory();
        await h.attach(file);
        h.end(h.start('Assistant', 'one'), answer: 'yes');
        h.start('Factchecker', 'two'); // never answered
        await h.saved;

        final again = AgentHistory();
        await again.attach(file);
        expect([for (final c in again.calls) c.asked], ['two', 'one']);
        expect(again.calls.last.answer, 'yes');
        expect(again.calls.first.error, 'the app stopped meanwhile');
      },
    );
  });

  test("the apps' pages say which agent, or why none", () {
    expect(AgentLink.state(false, 'https://h.ts.net'), startsWith('Off'));
    expect(AgentLink.state(true, ''), 'Not set up yet');
    expect(
      AgentLink.state(true, 'https://hermes.tail1234.ts.net/v1'),
      'hermes.tail1234.ts.net',
    );
  });
}
