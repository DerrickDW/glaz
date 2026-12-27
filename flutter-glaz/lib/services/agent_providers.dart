import 'dart:convert';

/// Which API an AI provider speaks.
enum AgentApi {
  /// OpenAI's chat completions: most servers and hosted APIs.
  chatCompletions,

  /// Anthropic's Messages API.
  anthropic,
}

/// A preset for the AI agent (services/agent.dart): the server and the
/// model it starts with, and what the settings page says of the key.
/// Every provider also takes the user's own headers and extra body
/// ([agentHeadersOf], [agentBodyOf]).
class AgentProvider {
  const AgentProvider({
    required this.id,
    required this.name,
    this.url = '',
    this.model = '',
    this.api = AgentApi.chatCompletions,
    this.urlHint = '',
    this.keyHelp = '',
    this.modelHelp = '',
  });

  /// Kept in the settings: never changes.
  final String id;
  final String name;

  /// The server and model it starts with; '' = the user gives one.
  final String url;
  final String model;
  final AgentApi api;

  /// What the settings page shows under its fields.
  final String urlHint;
  final String keyHelp;
  final String modelHelp;
}

/// The providers the AI agent's page offers, in its order; the first is
/// the default, and what glaz asked before there were presets.
const agentProviders = [
  AgentProvider(
    id: 'local',
    name: 'Self-hosted (Hermes, Ollama, LM Studio)',
    model: 'hermes-agent',
    urlHint: 'https://hermes.tail1234.ts.net or http://192.168.1.20:11434',
    keyHelp: "Hermes: API_SERVER_KEY in the server's .env; Ollama: none",
    modelHelp: 'Hermes: hermes-agent; Ollama: a model you pulled',
  ),
  AgentProvider(
    id: 'openai',
    name: 'OpenAI',
    url: 'https://api.openai.com/v1',
    model: 'gpt-4o-mini',
    keyHelp: 'From platform.openai.com, API keys',
  ),
  AgentProvider(
    id: 'openrouter',
    name: 'OpenRouter',
    url: 'https://openrouter.ai/api/v1',
    model: 'openai/gpt-4o-mini',
    keyHelp: 'From openrouter.ai, Keys',
    modelHelp: 'Any model id from openrouter.ai/models',
  ),
  AgentProvider(
    id: 'gemini',
    name: 'Google Gemini',
    url: 'https://generativelanguage.googleapis.com/v1beta/openai',
    // Google refuses retired models to new keys with a 404 (gemini-2.5-flash
    // since December 2026): ai.google.dev/gemini-api/docs/deprecations
    model: 'gemini-helium',
    keyHelp: 'From aistudio.google.com, Get API key',
    modelHelp: 'Any model id from ai.google.dev/gemini-api/docs/models',
  ),
  AgentProvider(
    id: 'anthropic',
    name: 'Anthropic',
    url: 'https://api.anthropic.com',
    model: 'claude-sonnet-4-5',
    api: AgentApi.anthropic,
    keyHelp: 'From console.anthropic.com, API keys',
  ),
  AgentProvider(
    id: 'deepseek',
    name: 'DeepSeek',
    url: 'https://api.deepseek.com',
    // deepseek-chat and deepseek-reasoner were retired in July 2026:
    // api-docs.deepseek.com/quick_start/pricing
    model: 'deepseek-flash',
    keyHelp: 'From platform.deepseek.com, API keys',
    modelHelp:
        'deepseek-flash or deepseek-v4-pro; they think first unless the '
        'extra body says {"thinking": {"type": "disabled"}}',
  ),
  AgentProvider(
    id: 'custom',
    name: 'Custom (OpenAI-compatible)',
    urlHint: 'https://example.com/v1',
    keyHelp: 'If the server wants one',
  ),
];

/// The provider of [id]; the first for an unknown one.
AgentProvider agentProviderOf(String id) => agentProviders.firstWhere(
  (p) => p.id == id,
  orElse: () => agentProviders.first,
);

/// The headers the user added to a provider's requests, as kept: a JSON
/// list of [name, value] pairs; none for '' or anything else.
List<(String, String)> agentHeadersOf(String json) {
  if (json.isEmpty) return const [];
  try {
    return [
      for (final pair in jsonDecode(json) as List)
        ((pair as List)[0] as String, pair[1] as String),
    ];
  } catch (_) {
    return const [];
  }
}

/// [headers] as kept, [agentHeadersOf]'s; '' for none.
String agentHeadersJson(List<(String, String)> headers) => headers.isEmpty
    ? ''
    : jsonEncode([
        for (final (name, value) in headers) [name, value],
      ]);

/// What is wrong with a header the user added, for the settings page and
/// the glasses; null when it can be sent. An empty name is left out.
String? agentHeaderError(String name, String value) {
  if (name.isEmpty) return null;
  if (!RegExp(r"^[!#$%&'*+\-.^_`|~0-9A-Za-z]+$").hasMatch(name)) {
    return 'header "$name": letters, digits and - only';
  }
  if (!RegExp(r'^[\t\x20-\x7e]*$').hasMatch(value)) {
    return 'header "$name": its value takes plain ASCII on one line';
  }
  return null;
}

/// The keys of a request's body that stay the phone's, whatever the extra
/// body says: the conversation, the system prompt (Anthropic's), and
/// `stream`, as the answer is read whole.
const agentBodyKept = {'messages', 'system', 'stream'};

/// The extra body the user typed, parsed: a JSON object, or what is wrong
/// with it; '' is none, an empty object.
({Map<String, Object?> body, String? error}) agentBodyOf(String text) {
  if (text.trim().isEmpty) return (body: const {}, error: null);
  try {
    final json = jsonDecode(text);
    if (json is! Map<String, Object?>) {
      return (body: const {}, error: 'not a JSON object: {"key": value}');
    }
    final kept = json.keys.where(agentBodyKept.contains);
    if (kept.isNotEmpty) {
      return (
        body: const {},
        error: '${kept.join(', ')}: the phone\'s own, not to be set here',
      );
    }
    return (body: json, error: null);
  } on FormatException catch (e) {
    return (body: const {}, error: 'not JSON: ${e.message}');
  }
}

/// [request] with the user's [extra] keys over its own: the extra body's
/// key wins, but for [agentBodyKept], which are always [request]'s.
Map<String, Object?> withExtraBody(
  Map<String, Object?> request,
  Map<String, Object?> extra,
) => {
  ...request,
  for (final MapEntry(:key, :value) in extra.entries)
    if (!agentBodyKept.contains(key)) key: value,
};

/// Whether plain http:// may go to [host]: only on the user's own network
/// or tailnet -- the phone itself, private and link-local addresses,
/// Tailscale's 100.64.0.0/10, *.ts.net, *.local, *.lan, *.home.arpa,
/// *.internal and names without a dot. Anywhere else, https:// only.
bool plainHttpAllowed(String host) {
  var h = host.toLowerCase();
  if (h.startsWith('[') && h.endsWith(']')) h = h.substring(1, h.length - 1);
  while (h.endsWith('.')) {
    h = h.substring(0, h.length - 1);
  }
  if (h.isEmpty) return false;
  final v4 = RegExp(r'^(\d+)\.(\d+)\.(\d+)\.(\d+)$').firstMatch(h);
  if (v4 != null) {
    final b = [for (var i = 1; i <= 4; i++) int.parse(v4[i]!)];
    if (b.any((x) => x > 255)) return false;
    return b[0] == 10 ||
        b[0] == 127 ||
        (b[0] == 172 && b[1] >= 16 && b[1] < 32) ||
        (b[0] == 192 && b[1] == 168) ||
        (b[0] == 169 && b[1] == 254) ||
        (b[0] == 100 && b[1] >= 64 && b[1] < 128);
  }
  if (h.contains(':')) {
    return h == '::1' ||
        RegExp(r'^f[cd][0-9a-f]{0,2}:').hasMatch(h) ||
        RegExp(r'^fe[89ab][0-9a-f]?:').hasMatch(h);
  }
  if (!h.contains('.')) return true;
  return const [
    '.ts.net',
    '.local',
    '.lan',
    '.home.arpa',
    '.internal',
    '.localhost',
  ].any(h.endsWith);
}
