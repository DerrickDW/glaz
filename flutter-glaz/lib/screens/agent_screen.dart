import 'package:flutter/material.dart';

import '../services/agent_history.dart';
import '../services/agent_providers.dart';
import '../services/photos.dart';
import '../services/services.dart';
import '../theme.dart';

/// The AI agent's settings: its provider, and that provider's server, key,
/// model, headers and extra body. On its page ([AgentScreen]), from monkey-glaz > More > Services and
/// from Assistant's and Factchecker's pages. Phone only: none of it goes
/// to the glasses.
class AgentSettings extends StatefulWidget {
  const AgentSettings({super.key});

  @override
  State<AgentSettings> createState() => _AgentSettingsState();
}

class _AgentSettingsState extends State<AgentSettings> {
  final _settings = Services.instance.settings;
  late final _url = TextEditingController(text: _settings.agentTyped('url'));
  late final _key = TextEditingController(text: _settings.agentTyped('key'));
  late final _model = TextEditingController(
    text: _settings.agentTyped('model'),
  );
  late final _body = TextEditingController(text: _settings.agentBody);
  late var _headers = _headerRows();
  bool _showKey = false;

  List<_HeaderRow> _headerRows() => [
    for (final (name, value) in _settings.agentHeaders) _HeaderRow(name, value),
  ];

  @override
  void dispose() {
    _url.dispose();
    _key.dispose();
    _model.dispose();
    _body.dispose();
    for (final h in _headers) {
      h.dispose();
    }
    super.dispose();
  }

  void _pick(String? id) {
    if (id == null) return;
    setState(() {
      _settings.agentProvider = id;
      _url.text = _settings.agentTyped('url');
      _key.text = _settings.agentTyped('key');
      _model.text = _settings.agentTyped('model');
      _body.text = _settings.agentBody;
      for (final h in _headers) {
        h.dispose();
      }
      _headers = _headerRows();
    });
  }

  /// The rows with a name, as kept; a row being typed waits for its name.
  void _saveHeaders() {
    _settings.agentHeaders = [
      for (final h in _headers)
        if (h.name.text.trim().isNotEmpty)
          (h.name.text.trim(), h.value.text.trim()),
    ];
    setState(() {});
  }

  void _addHeader() => setState(() => _headers.add(_HeaderRow('', '')));

  void _removeHeader(_HeaderRow h) {
    _headers.remove(h);
    h.dispose();
    _saveHeaders();
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final provider = agentProviderOf(_settings.agentProvider);
    final urlHint = provider.url.isNotEmpty ? provider.url : provider.urlHint;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 24, 4, 8),
          child: Text('AI agent', style: text.titleMedium),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
          child: Text(
            'Assistant and Factchecker ask it: a server of your own (Hermes '
            'Agent, Ollama, LM Studio), a hosted AI, or any server that '
            'speaks the OpenAI chat API. Kept on the phone, never sent to '
            'the glasses.',
            style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                DropdownButtonFormField<String>(
                  initialValue: provider.id,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Provider'),
                  items: [
                    for (final p in agentProviders)
                      DropdownMenuItem(
                        value: p.id,
                        child: Text(p.name, overflow: TextOverflow.ellipsis),
                      ),
                  ],
                  onChanged: _pick,
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _url,
                  keyboardType: TextInputType.url,
                  autocorrect: false,
                  decoration: InputDecoration(
                    labelText: 'Server',
                    hintText: urlHint,
                    helperText: provider.url.isNotEmpty
                        ? 'Empty: the provider\'s own'
                        : 'http:// on your network or tailnet only',
                  ),
                  onChanged: (v) => _settings.agentUrl = v,
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _key,
                  obscureText: !_showKey,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: InputDecoration(
                    labelText: 'Key',
                    helperText: provider.keyHelp,
                    suffixIcon: IconButton(
                      icon: Icon(
                        _showKey ? Icons.visibility_off : Icons.visibility,
                      ),
                      onPressed: () => setState(() => _showKey = !_showKey),
                    ),
                  ),
                  onChanged: (v) => _settings.agentKey = v,
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _model,
                  autocorrect: false,
                  decoration: InputDecoration(
                    labelText: 'Model',
                    hintText: provider.model,
                    helperText: provider.modelHelp.isNotEmpty
                        ? provider.modelHelp
                        : provider.model.isNotEmpty
                        ? 'Empty: ${provider.model}'
                        : null,
                    helperMaxLines: 3,
                  ),
                  onChanged: (v) => _settings.agentModel = v,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        _extras(context),
      ],
    );
  }

  /// The headers and the extra body the user adds to every request.
  Widget _extras(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final note = text.bodySmall?.copyWith(color: scheme.onSurfaceVariant);
    final body = agentBodyOf(_body.text);
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Headers', style: text.titleSmall),
            const SizedBox(height: 4),
            Text(
              'Sent with every request to this provider, over its own: a '
              "proxy's key, a feature switched on. Kept as the key is, for "
              'this provider only.',
              style: note,
            ),
            for (final h in _headers)
              Padding(
                key: ObjectKey(h),
                padding: const EdgeInsets.only(top: 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      flex: 2,
                      child: TextField(
                        controller: h.name,
                        autocorrect: false,
                        enableSuggestions: false,
                        decoration: InputDecoration(
                          labelText: 'Name',
                          errorText: agentHeaderError(
                            h.name.text.trim(),
                            h.value.text.trim(),
                          ),
                          errorMaxLines: 3,
                        ),
                        onChanged: (_) => _saveHeaders(),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      flex: 3,
                      child: TextField(
                        controller: h.value,
                        obscureText: !h.shown,
                        autocorrect: false,
                        enableSuggestions: false,
                        decoration: InputDecoration(
                          labelText: 'Value',
                          suffixIcon: IconButton(
                            icon: Icon(
                              h.shown ? Icons.visibility_off : Icons.visibility,
                            ),
                            onPressed: () => setState(() => h.shown = !h.shown),
                          ),
                        ),
                        onChanged: (_) => _saveHeaders(),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Remove',
                      icon: const Icon(Icons.close),
                      onPressed: () => _removeHeader(h),
                    ),
                  ],
                ),
              ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                icon: const Icon(Icons.add),
                label: const Text('Add header'),
                onPressed: _addHeader,
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _body,
              autocorrect: false,
              enableSuggestions: false,
              keyboardType: TextInputType.multiline,
              minLines: 2,
              maxLines: 8,
              style: const TextStyle(fontFamily: 'monospace'),
              decoration: InputDecoration(
                labelText: 'Extra body (JSON)',
                hintText: '{"temperature": 0.3}',
                helperText:
                    'Merged into every request: its keys win over the '
                    "phone's, but messages, system and stream, which stay "
                    "the phone's",
                helperMaxLines: 3,
                errorText: body.error,
                errorMaxLines: 3,
              ),
              onChanged: (v) {
                _settings.agentBody = v;
                setState(() {});
              },
            ),
          ],
        ),
      ),
    );
  }
}

/// A header being edited: its name and value, and whether the value shows.
class _HeaderRow {
  _HeaderRow(String name, String value)
    : name = TextEditingController(text: name),
      value = TextEditingController(text: value);
  final TextEditingController name;
  final TextEditingController value;
  bool shown = false;

  void dispose() {
    name.dispose();
    value.dispose();
  }
}

/// The AI agent's page: its settings, then what it was asked.
class AgentScreen extends StatelessWidget {
  const AgentScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('AI agent')),
    body: ListView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      children: [const AgentSettings(), AgentRequests(AgentHistory.instance)],
    ),
  );
}

/// What the AI agent was asked, newest first: who asked, when, how long it
/// took, and the start of the answer or what went wrong; a tap shows all
/// that is kept of it.
class AgentRequests extends StatelessWidget {
  const AgentRequests(this.history, {super.key});
  final AgentHistory history;

  static String took(AgentCall c) {
    final t = c.took;
    if (t == null) return 'waiting..';
    return t.inSeconds >= 1 ? '${t.inSeconds} s' : '${t.inMilliseconds} ms';
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: history,
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 24, 0, 8),
            child: Row(
              children: [
                Expanded(child: Text('Requests', style: text.titleMedium)),
                if (history.calls.isNotEmpty)
                  TextButton(
                    onPressed: history.clear,
                    child: const Text('Clear'),
                  ),
              ],
            ),
          ),
          if (history.calls.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 0),
              child: Text(
                'Nothing asked yet. Assistant and Factchecker requests are '
                'listed here, the newest ${AgentHistory.kept}.',
                style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
            )
          else
            Card(
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  for (final c in history.calls)
                    ListTile(
                      leading: Icon(
                        !c.done
                            ? Icons.hourglass_empty
                            : c.error == null
                            ? Icons.check_circle_outline
                            : Icons.error_outline,
                        color: c.done && c.error != null
                            ? scheme.error
                            : scheme.primary,
                      ),
                      title: Text(
                        '${c.who.isEmpty ? 'Agent' : c.who} · '
                        '${stampLabel(c.at)} · ${took(c)}',
                      ),
                      subtitle: Text(
                        '${c.asked}\n'
                        '${c.error ?? c.answer ?? ''}',
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                      ),
                      onTap: () => _show(context, c),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  void _show(BuildContext context, AgentCall c) => showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text('${c.who.isEmpty ? 'Agent' : c.who} · ${took(c)}'),
      content: SingleChildScrollView(
        child: SelectableText(
          'Asked:\n${c.asked}\n\n'
          '${c.error != null ? 'Went wrong:\n${c.error}' : 'Answered:\n${c.answer ?? '..'}'}',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
    ),
  );
}

/// The agent an app asks, in a row: its server, or why there is none; a
/// tap opens its settings. On Assistant's and Factchecker's pages.
class AgentLink extends StatelessWidget {
  const AgentLink({super.key});

  /// What the row says of the agent now.
  static String state(bool on, String url) {
    if (!on) return 'Off: monkey-glaz > More > Services';
    if (url.isEmpty) return 'Not set up yet';
    return Uri.tryParse(url)?.host.isNotEmpty == true
        ? Uri.parse(url).host
        : url;
  }

  @override
  Widget build(BuildContext context) {
    final settings = Services.instance.settings;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: ListenableBuilder(
        listenable: settings,
        builder: (context, _) => ListTile(
          leading: const Icon(Icons.hub_outlined, color: FrameColors.skyBlue),
          title: const Text('AI agent'),
          subtitle: Text(state(settings.serviceOn('agent'), settings.agentUrl)),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.of(
            context,
          ).push(MaterialPageRoute<void>(builder: (_) => const AgentScreen())),
        ),
      ),
    );
  }
}
