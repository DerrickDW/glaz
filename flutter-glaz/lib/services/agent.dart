import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../settings.dart';
import 'agent_history.dart';
import 'agent_providers.dart';

/// One message of a conversation, as chat APIs take them.
class AgentMessage {
  const AgentMessage(this.role, this.content, {this.images = const []});
  final String role; // 'system', 'user' or 'assistant'
  final String content;

  /// JPEGs that go with a user message.
  final List<Uint8List> images;

  /// Without its pictures: what the conversation keeps of it.
  AgentMessage get textOnly => images.isEmpty
      ? this
      : AgentMessage(role, '$content\n(${images.length} photo(s) were here)');

  Map<String, Object> toJson() => {
    'role': role,
    'content': images.isEmpty
        ? content
        : [
            {'type': 'text', 'text': content},
            for (final jpeg in images)
              {
                'type': 'image_url',
                'image_url': {
                  'url': 'data:image/jpeg;base64,${base64.encode(jpeg)}',
                },
              },
          ],
  };
}

/// The agent did not answer; [message] says why, for the glasses.
class AgentError implements Exception {
  AgentError(this.message);
  final String message;

  @override
  String toString() => message;
}

/// The AI agent the phone's apps ask -- Assistant, Factchecker -- as set
/// in monkey-glaz > More > Services, AI agent; null when it is off or not set up
/// ([noAgent] says which). Its provider (agent_providers.dart) picks the
/// API. [who] asks: its requests are listed under that name in the
/// agent's history (agent_history.dart).
Agent? agentFrom(Settings s, {String who = ''}) {
  if (!s.serviceOn('agent') || s.agentUrl.isEmpty) return null;
  return switch (agentProviderOf(s.agentProvider).api) {
    AgentApi.chatCompletions => ChatCompletionsAgent(
      url: s.agentUrl,
      key: s.agentKey,
      model: s.agentModel,
      extraHeaders: s.agentHeaders,
      extraBody: s.agentBody,
      who: who,
      history: AgentHistory.instance,
    ),
    AgentApi.anthropic => AnthropicAgent(
      url: s.agentUrl,
      key: s.agentKey,
      model: s.agentModel,
      extraHeaders: s.agentHeaders,
      extraBody: s.agentBody,
      who: who,
      history: AgentHistory.instance,
    ),
  };
}

/// Why [agentFrom] gave none, for the glasses.
String noAgent(Settings s) => s.serviceOn('agent')
    ? 'Set up the AI agent: monkey-glaz > More > Services'
    : 'The AI agent is off: monkey-glaz > More > Services';

/// What the assistant asks: anything that takes a conversation and answers
/// it with text. [wait]: how long an answer may take, when not the agent's
/// own.
abstract class Agent {
  Future<String> ask(List<AgentMessage> messages, {Duration? wait});
}

/// An agent over HTTP: one POST per question, to [url] with [key], asking
/// [model], with the user's [extraHeaders] and [extraBody]. Notes each
/// request in [history]; turns what goes wrong into an [AgentError] for
/// the glasses. The API itself is the subclass's.
abstract class HttpAgent implements Agent {
  HttpAgent({
    required this.url,
    required this.key,
    required this.model,
    this.extraHeaders = const [],
    this.extraBody = '',
    this.who = '',
    this.history,
    http.Client? client,
  }) : _client = client ?? http.Client();

  /// The app asking, for [history].
  final String who;

  /// Where each request is noted, with its answer; none: not noted.
  final AgentHistory? history;

  /// The server's address, as the user or the provider gave it.
  final String url;
  final String key;
  final String model;

  /// The user's headers, sent after the API's own and over them (a name
  /// matches whatever its case); an empty name is left out.
  final List<(String, String)> extraHeaders;

  /// The user's JSON object, merged into every [request] (withExtraBody);
  /// '' = none.
  final String extraBody;
  final http.Client _client;

  /// An agent may run tools before it answers.
  static const timeout = Duration(seconds: 120);

  /// Where the requests go, from [url].
  Uri get uri;

  /// The request's headers, but its Content-Type.
  Map<String, String> get headers;

  /// The request's body, for [messages].
  Map<String, Object> request(List<AgentMessage> messages);

  /// The answer's text, from the body of a 200; throws on anything else,
  /// an [AgentError] when it can say what.
  String answer(Map json);

  /// What is sent: the API's [headers] with the user's over them.
  Map<String, String> get allHeaders {
    final all = {'Content-Type': 'application/json', ...headers};
    for (final (name, value) in extraHeaders) {
      if (name.isEmpty) continue;
      final error = agentHeaderError(name, value);
      if (error != null) throw AgentError('$error; fix it in $_where');
      all.removeWhere((k, _) => k.toLowerCase() == name.toLowerCase());
      all[name] = value;
    }
    return all;
  }

  /// What is sent for [messages]: [request] with the user's [extraBody].
  Map<String, Object?> bodyFor(List<AgentMessage> messages) {
    final extra = agentBodyOf(extraBody);
    if (extra.error != null) {
      throw AgentError('extra body ${extra.error}; fix it in $_where');
    }
    return withExtraBody(request(messages), extra.body);
  }

  static const _where = 'monkey-glaz > More > Services, AI agent';

  /// The answer's text, from the body of a 200 as it came.
  String answerOf(String body) => answer(jsonDecode(body) as Map);

  /// [url] without the slashes it ends in.
  static String trimmed(String url) {
    var base = url.trim();
    while (base.endsWith('/')) {
      base = base.substring(0, base.length - 1);
    }
    return base;
  }

  /// [url] made an endpoint: as given when it ends in [path] already;
  /// [path] after it when it has a path of its own ('/v1beta/openai'),
  /// '/v1' and [path] when it is the host only.
  static Uri endpointFor(String url, String path) {
    final base = trimmed(url);
    if (base.endsWith(path)) return Uri.parse(base);
    final hostOnly = (Uri.tryParse(base)?.path ?? '').isEmpty;
    return Uri.parse(hostOnly ? '$base/v1$path' : '$base$path');
  }

  @override
  Future<String> ask(List<AgentMessage> messages, {Duration? wait}) async {
    final asked = messages.lastWhere(
      (m) => m.role == 'user',
      orElse: () => const AgentMessage('user', ''),
    );
    final call = history?.start(who, asked.content);
    try {
      final answer = await _ask(messages, wait ?? timeout);
      if (call != null) history!.end(call, answer: answer);
      return answer;
    } on AgentError catch (e) {
      if (call != null) history!.end(call, error: e.message);
      rethrow;
    }
  }

  Future<String> _ask(List<AgentMessage> messages, Duration limit) async {
    final to = uri;
    if (to.isScheme('http') && !plainHttpAllowed(to.host)) {
      throw AgentError(
        'plain http:// only on your network or tailnet; use https://',
      );
    }
    final sent = allHeaders;
    final body = jsonEncode(bodyFor(messages));
    final http.Response r;
    try {
      r = await _client.post(to, headers: sent, body: body).timeout(limit);
    } on TimeoutException {
      throw AgentError('no answer in ${limit.inSeconds} s');
    } catch (e) {
      throw AgentError('cannot reach the agent: $e');
    }
    if (r.statusCode == 401 || r.statusCode == 403) {
      throw AgentError('the agent refused the key (${r.statusCode})');
    }
    if (r.isRedirect || (r.statusCode >= 300 && r.statusCode < 400)) {
      // a POST is not sent on to another address; the user fixes the one
      // they gave: http:// for an https:// server, say
      final where = r.headers['location'];
      throw AgentError(
        'the server sends elsewhere (${r.statusCode})'
        '${where == null ? '' : ': $where'}; put that in Server',
      );
    }
    if (r.statusCode != 200) {
      var why = _errorText(r);
      if (why.isEmpty && r.statusCode == 404) why = 'check Server and Model';
      throw AgentError(
        'agent error ${r.statusCode}${why.isEmpty ? '' : ': $why'}',
      );
    }
    final String text;
    try {
      text = answerOf(utf8.decode(r.bodyBytes, allowMalformed: true)).trim();
    } on AgentError {
      rethrow;
    } catch (_) {
      throw AgentError('the agent answered something else');
    }
    // nothing would show on the glasses, nor be read: said as an error
    if (text.isEmpty) throw AgentError('the agent answered nothing');
    return text;
  }

  /// What a hosted API says went wrong ({"error": {"message": ..}}, as
  /// OpenAI and Anthropic answer; Gemini's OpenAI endpoint wraps it in a
  /// list), cut short; '' when it says nothing.
  static String _errorText(http.Response r) {
    try {
      var body = jsonDecode(utf8.decode(r.bodyBytes));
      if (body is List) body = body.first;
      final error = (body as Map)['error'];
      final text = (error is Map ? error['message'] : error) as String;
      return text.length > 120 ? '${text.substring(0, 120)}..' : text;
    } catch (_) {
      return '';
    }
  }
}

/// An OpenAI-compatible chat completions endpoint: Hermes Agent's API
/// server (`hermes gateway`, model 'hermes-agent'), Ollama, LM Studio,
/// OpenAI, OpenRouter, Google Gemini's OpenAI endpoint, DeepSeek, or any
/// other.
/// Hermes runs its own tools on its own host; what the glasses can do
/// comes back as commands in the text (services/assistant.dart).
class ChatCompletionsAgent extends HttpAgent {
  ChatCompletionsAgent({
    required super.url,
    required super.key,
    required super.model,
    super.extraHeaders,
    super.extraBody,
    super.who,
    super.history,
    super.client,
  });

  static const timeout = HttpAgent.timeout;

  /// Where the requests go, from [url]: with or without the trailing /v1,
  /// https://hermes.tail1234.ts.net or http://hermes.tail1234.ts.net:8642;
  /// or an API's own base, https://openrouter.ai/api/v1.
  static Uri endpoint(String url) =>
      HttpAgent.endpointFor(url, '/chat/completions');

  @override
  Uri get uri => endpoint(url);

  @override
  Map<String, String> get headers => {
    if (key.isNotEmpty) 'Authorization': 'Bearer $key',
  };

  @override
  Map<String, Object> request(List<AgentMessage> messages) => {
    'model': model,
    'messages': [for (final m in messages) m.toJson()],
  };

  @override
  String answer(Map json) {
    final choice = (json['choices'] as List).first as Map;
    final message = choice['message'] as Map;
    return _answer(
      textOf(message['content']),
      _reasoned(message),
      choice['finish_reason'] as String?,
    );
  }

  /// Also the chunks of an answer streamed, `data: {...}` lines to `data:
  /// [DONE]`, which a server may send though nothing asked for them.
  @override
  String answerOf(String body) {
    final text = body.trimLeft();
    if (!text.startsWith('data:') && !text.startsWith('event:')) {
      return super.answerOf(body);
    }
    final out = StringBuffer();
    var reasoned = false;
    String? finish;
    for (final line in const LineSplitter().convert(text)) {
      if (!line.startsWith('data:')) continue;
      final data = line.substring(5).trim();
      if (data.isEmpty || data == '[DONE]') continue;
      final chunk = jsonDecode(data) as Map;
      final error = chunk['error'];
      if (error != null) {
        throw AgentError(
          'agent error: ${error is Map ? error['message'] : error}',
        );
      }
      final choices = chunk['choices'] as List? ?? const [];
      if (choices.isEmpty) continue;
      final choice = choices.first as Map;
      final delta = (choice['delta'] ?? choice['message']) as Map? ?? const {};
      out.write(textOf(delta['content']));
      reasoned |= _reasoned(delta);
      finish = choice['finish_reason'] as String? ?? finish;
    }
    return _answer(out.toString(), reasoned, finish);
  }

  /// A message's content: a string, or parts, of which the text ones.
  static String textOf(Object? content) => switch (content) {
    final String s => s,
    final List parts => [
      for (final p in parts)
        if (p is Map && p['type'] == 'text' && p['text'] is String) p['text'],
    ].join(),
    _ => '',
  };

  /// Whether the model reasoned apart from its answer: `reasoning_content`
  /// (llama.cpp, LM Studio, DeepSeek, Gemma in AI Edge Gallery's servers)
  /// or `reasoning` (Ollama, OpenRouter).
  static bool _reasoned(Map m) => [
    m['reasoning_content'],
    m['reasoning'],
  ].any((r) => r is String && r.trim().isNotEmpty);

  /// The answer of [text] without the model's thinking; an [AgentError]
  /// when thinking was all it gave, else what to change.
  static String _answer(String text, bool reasoned, String? finish) {
    final answer = withoutThinking(text);
    if (answer.isNotEmpty || !(reasoned || text.trim().isNotEmpty)) {
      return answer;
    }
    throw AgentError(
      finish == 'length'
          ? 'the model ran out of tokens while thinking: '
                'raise its max tokens or turn thinking off'
          : 'the model only thought and gave no answer: turn thinking off',
    );
  }

  static final _thought = RegExp(
    r'<(think|thinking|thought)>[\s\S]*?</\1>',
    caseSensitive: false,
  );
  static final _unclosed = RegExp(
    r'<(think|thinking|thought)>[\s\S]*$',
    caseSensitive: false,
  );
  static final _closing = RegExp(
    r'</(think|thinking|thought)>',
    caseSensitive: false,
  );
  static final _template = RegExp(
    r'<(end_of_turn|start_of_turn|eos|bos)>(model\n?|user\n?)?',
  );

  /// [text] without the model's reasoning, which the glasses would show
  /// and the voice read in place of the answer: `<think>..</think>` (Qwen,
  /// DeepSeek R1 and others through Ollama or LM Studio), one never closed
  /// (cut short while thinking), the end of one the chat template opened;
  /// and the chat template's own tokens a server left in (Gemma's
  /// `<end_of_turn>`).
  static String withoutThinking(String text) {
    var t = text.replaceAll(_thought, '').replaceAll(_unclosed, '');
    final close = _closing.allMatches(t).lastOrNull;
    if (close != null) t = t.substring(close.end);
    return t.replaceAll(_template, '').trim();
  }
}

/// Anthropic's Messages API: the key in x-api-key, the system prompt
/// apart from the conversation, photos as base64 image blocks.
class AnthropicAgent extends HttpAgent {
  AnthropicAgent({
    required super.url,
    required super.key,
    required super.model,
    super.extraHeaders,
    super.extraBody,
    super.who,
    super.history,
    super.client,
  });

  /// The API version the requests are written for.
  static const version = '2023-06-01';

  /// The longest answer asked for, in tokens: the API wants a limit.
  static const maxTokens = 4096;

  /// Where the requests go, from [url]: https://api.anthropic.com, with or
  /// without /v1.
  static Uri endpoint(String url) => HttpAgent.endpointFor(url, '/messages');

  @override
  Uri get uri => endpoint(url);

  @override
  Map<String, String> get headers => {
    'x-api-key': key,
    'anthropic-version': version,
  };

  /// The system messages go in 'system'; the rest are the conversation,
  /// one message per turn: the API wants user and assistant in turn, so
  /// two of the same in a row become one.
  @override
  Map<String, Object> request(List<AgentMessage> messages) {
    final system = [
      for (final m in messages)
        if (m.role == 'system') m.content,
    ].join('\n\n');
    final turns = <(String, List<Map<String, Object>>)>[];
    for (final m in messages) {
      if (m.role == 'system') continue;
      final blocks = blocksOf(m);
      if (turns.isNotEmpty && turns.last.$1 == m.role) {
        turns.last.$2.addAll(blocks);
      } else {
        turns.add((m.role, blocks));
      }
    }
    return {
      'model': model,
      'max_tokens': maxTokens,
      if (system.isNotEmpty) 'system': system,
      'messages': [
        for (final (role, blocks) in turns)
          {
            'role': role,
            'content': blocks.length == 1 && blocks.single['type'] == 'text'
                ? blocks.single['text']!
                : blocks,
          },
      ],
    };
  }

  /// [m]'s photos, then its text: the order Anthropic recommends.
  static List<Map<String, Object>> blocksOf(AgentMessage m) => [
    for (final jpeg in m.images)
      {
        'type': 'image',
        'source': {
          'type': 'base64',
          'media_type': 'image/jpeg',
          'data': base64.encode(jpeg),
        },
      },
    if (m.content.isNotEmpty || m.images.isEmpty)
      {'type': 'text', 'text': m.content},
  ];

  @override
  String answer(Map json) => [
    for (final block in json['content'] as List)
      if (block['type'] == 'text') block['text'] as String,
  ].join('\n');
}
