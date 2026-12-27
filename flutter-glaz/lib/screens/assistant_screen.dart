import 'package:flutter/material.dart';

import '../services/assistant.dart';
import '../services/photos.dart';
import '../services/speech.dart';
import '../services/voice.dart';
import '../services/services.dart';
import '../theme.dart';
import 'agent_screen.dart';
import 'assistant_chat_screen.dart';

/// The agent the glasses' Assistant asks (its settings are the AI agent
/// service's), the language it hears, and the chats with it: on
/// Assistant's page in the Menu tab, under its settings for the glasses.
/// Phone only: none of it goes to the glasses.
class AssistantSettings extends StatefulWidget {
  const AssistantSettings({super.key});

  @override
  State<AssistantSettings> createState() => _AssistantSettingsState();
}

class _AssistantSettingsState extends State<AssistantSettings> {
  final _settings = Services.instance.settings;
  final _assistant = Services.instance.assistant;

  @override
  void initState() {
    super.initState();
    _assistant.prepare().ignore();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _assistant,
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 24),
          const AgentLink(),
          const SizedBox(height: 16),
          _Language(_assistant),
          const SizedBox(height: 16),
          Card(
            clipBehavior: Clip.antiAlias,
            child: ListenableBuilder(
              listenable: _settings,
              builder: (context, _) => SwitchListTile(
                secondary: const Icon(
                  Icons.photo_library_outlined,
                  color: FrameColors.skyBlue,
                ),
                title: const Text('Photos and recordings'),
                subtitle: const Text(
                  "The agent may see monkey-glaz's photos, read the recordings' "
                  'transcripts and take a photo with the glasses.',
                ),
                value: _settings.agentFiles,
                onChanged: (on) => _settings.agentFiles = on,
              ),
            ),
          ),
          const SizedBox(height: 16),
          Card(
            clipBehavior: Clip.antiAlias,
            child: ListenableBuilder(
              listenable: _settings,
              builder: (context, _) => SwitchListTile(
                secondary: const Icon(
                  Icons.touch_app_outlined,
                  color: FrameColors.skyBlue,
                ),
                title: const Text('Control the glasses'),
                subtitle: const Text(
                  'The agent may open apps, change their settings, press '
                  'buttons and show notifications when asked to.',
                ),
                value: _settings.agentCommands,
                onChanged: (on) => _settings.agentCommands = on,
              ),
            ),
          ),
          const SizedBox(height: 16),
          Card(
            clipBehavior: Clip.antiAlias,
            child: ListenableBuilder(
              listenable: _settings,
              builder: (context, _) => ListTile(
                leading: const Icon(
                  Icons.edit_note,
                  color: FrameColors.skyBlue,
                ),
                title: const Text('System prompt'),
                subtitle: Text(
                  _settings.assistantPrompt.isEmpty
                      ? "glaz's own: the glasses, how to answer, the commands"
                      : 'Your own',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => AssistantPromptScreen(_assistant),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          _ReadAloud(_assistant),
          const SizedBox(height: 16),
          _Chats(_assistant),
        ],
      ),
    );
  }
}

/// The assistant's system prompt, glaz's own until the user writes
/// another: its parts in braces, filled in for each question
/// (services/assistant.dart, systemPrompt); Reset brings glaz's back,
/// Preview shows what the agent is told now.
class AssistantPromptScreen extends StatefulWidget {
  const AssistantPromptScreen(this.assistant, {super.key});
  final AssistantService assistant;

  @override
  State<AssistantPromptScreen> createState() => _AssistantPromptScreenState();
}

class _AssistantPromptScreenState extends State<AssistantPromptScreen> {
  late final _settings = widget.assistant.settings;
  late final _prompt = TextEditingController(
    text: _settings.assistantPrompt.isEmpty
        ? defaultPromptTemplate
        : _settings.assistantPrompt,
  );

  @override
  void dispose() {
    _prompt.dispose();
    super.dispose();
  }

  /// glaz's own, typed back or emptied, is kept as none: it follows glaz.
  void _save(String text) {
    final own =
        text.trim().isEmpty || text.trim() == defaultPromptTemplate.trim();
    _settings.assistantPrompt = own ? '' : text;
    setState(() {});
  }

  void _reset() {
    _prompt.text = defaultPromptTemplate;
    _save(defaultPromptTemplate);
  }

  void _preview() => showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('What the agent is told'),
      content: SingleChildScrollView(
        child: SelectableText(
          systemPrompt(_settings, model: widget.assistant.link.model),
          style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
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

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final note = text.bodySmall?.copyWith(color: scheme.onSurfaceVariant);
    final own = _settings.assistantPrompt.isEmpty;
    return Scaffold(
      appBar: AppBar(
        title: const Text('System prompt'),
        actions: [
          IconButton(
            tooltip: 'Preview',
            icon: const Icon(Icons.visibility_outlined),
            onPressed: _preview,
          ),
          IconButton(
            tooltip: 'Reset to default',
            icon: const Icon(Icons.restart_alt),
            onPressed: own ? null : _reset,
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            own
                ? "glaz's own prompt. Edit it to make it yours; Reset brings "
                      'it back.'
                : 'Your own prompt. Reset brings back glaz\'s.',
            style: note,
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _prompt,
            keyboardType: TextInputType.multiline,
            minLines: 8,
            maxLines: null,
            style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
            decoration: const InputDecoration(
              border: OutlineInputBorder(),
              alignLabelWithHint: true,
              labelText: 'Prompt',
            ),
            onChanged: _save,
          ),
          const SizedBox(height: 16),
          Text('Filled in for each question', style: text.titleSmall),
          const SizedBox(height: 4),
          for (final MapEntry(:key, :value) in promptParts.entries)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: '{$key}  ',
                      style: const TextStyle(fontFamily: 'monospace'),
                    ),
                    TextSpan(text: value),
                  ],
                ),
                style: note,
              ),
            ),
          const SizedBox(height: 12),
          Text(
            'With Control the glasses on, a prompt without {commands} gets '
            'them at its end, and the apps with them; with Photos and '
            'recordings on, one without {files} gets those. A switch that '
            'is off adds nothing, and the phone runs none of its commands '
            'whatever the prompt says.',
            style: note,
          ),
        ],
      ),
    );
  }
}

/// Whether answers are read aloud too, and where they would go now: the
/// glasses' own speaker, or headphones.
class _ReadAloud extends StatefulWidget {
  const _ReadAloud(this.assistant);
  final AssistantService assistant;

  @override
  State<_ReadAloud> createState() => _ReadAloudState();
}

class _ReadAloudState extends State<_ReadAloud> {
  late Future<Headphones>? _now = widget.assistant.whereSpoken();

  void _check() => setState(() => _now = widget.assistant.whereSpoken());

  @override
  Widget build(BuildContext context) {
    final settings = widget.assistant.settings;
    final scheme = Theme.of(context).colorScheme;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: ListenableBuilder(
        listenable: settings,
        builder: (context, _) => Column(
          children: [
            SwitchListTile(
              secondary: const Icon(
                Icons.headphones,
                color: FrameColors.skyBlue,
              ),
              title: const Text('Read answers aloud'),
              subtitle: const Text(
                'On the glasses\' own speaker (Halo\'s), else in headphones '
                '-- never the phone\'s speaker or a Bluetooth speaker. Off: '
                'on the glasses\' screen only.',
              ),
              value: settings.assistantSpeaks,
              onChanged: (on) {
                settings.assistantSpeaks = on;
                _check();
              },
            ),
            if (settings.assistantSpeaks)
              SwitchListTile(
                secondary: const Icon(
                  Icons.bluetooth_audio,
                  color: FrameColors.skyBlue,
                ),
                title: const Text('Headphones first'),
                subtitle: const Text(
                  'In headphones before the glasses\' speaker, Halo over LE '
                  'Audio among them. Halo can take LE Audio and play '
                  'nothing, which the phone cannot tell.',
                ),
                value: settings.assistantHeadphonesFirst,
                onChanged: (on) {
                  settings.assistantHeadphonesFirst = on;
                  _check();
                },
              ),
            if (settings.assistantSpeaks && _now != null)
              FutureBuilder<Headphones>(
                future: _now,
                builder: (context, snap) {
                  final h = snap.data;
                  return ListTile(
                    dense: true,
                    leading: Icon(
                      h == null
                          ? Icons.hourglass_empty
                          : h.ok
                          ? Icons.check_circle_outline
                          : Icons.volume_off,
                      color: h?.ok == true ? scheme.primary : scheme.outline,
                    ),
                    title: Text(
                      h == null
                          ? 'Checking...'
                          : h.ok
                          ? 'Now: ${h.name ?? 'headphones'}'
                          : 'Now silent: ${h.why ?? 'no headphones'}',
                    ),
                    trailing: IconButton(
                      icon: const Icon(Icons.refresh),
                      onPressed: _check,
                    ),
                  );
                },
              ),
          ],
        ),
      ),
    );
  }
}

/// The language questions are heard in, and whether it is on the phone.
class _Language extends StatelessWidget {
  const _Language(this.assistant);
  final AssistantService assistant;

  @override
  Widget build(BuildContext context) {
    final settings = assistant.settings;
    final scheme = Theme.of(context).colorScheme;
    final down = assistant.downloading;
    final status = assistant.transcriber == null
        ? 'No speech recognition on this phone'
        : assistant.modelError != null
        ? 'Could not get the language: ${assistant.modelError}'
        : down != null
        ? 'Downloading the language: ${(down * 100).round()}%'
        : switch (assistant.model) {
            SpeechModel.available => 'Ready, on the phone',
            SpeechModel.unavailable => 'This phone cannot recognize it',
            SpeechModel.downloadable ||
            SpeechModel.downloading => 'Waiting to download',
            null => 'Checking...',
          };
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            DropdownButtonFormField<String>(
              initialValue: settings.assistantLanguage,
              decoration: const InputDecoration(
                labelText: 'Language you ask in',
              ),
              items: [
                for (final (tag, name) in speechLanguages)
                  DropdownMenuItem(value: tag, child: Text(name)),
              ],
              onChanged: (v) {
                if (v != null) settings.assistantLanguage = v;
              },
            ),
            const SizedBox(height: 8),
            if (down != null) LinearProgressIndicator(value: down),
            SelectableText(
              status,
              style: TextStyle(
                color: assistant.modelError != null
                    ? scheme.error
                    : scheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The chats kept on the phone, the one asked last first: a tap goes on
/// with one, from the phone and from the glasses.
class _Chats extends StatelessWidget {
  const _Chats(this.assistant);
  final AssistantService assistant;

  void _open(BuildContext context, AssistantChat? chat) {
    if (chat == null) {
      assistant.newChat();
    } else {
      assistant.open(chat);
    }
    Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => AssistantChatScreen(chat)));
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 8, 4, 8),
          child: Text('Chats', style: text.titleMedium),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
          child: Text(
            'The glasses ask in the chat picked here, or in a new one after '
            '${AssistantService.forget.inMinutes} minutes of silence.',
            style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ),
        Card(
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              ListTile(
                leading: const Icon(Icons.add_comment_outlined),
                title: const Text('New chat'),
                subtitle: const Text('Ask in writing, as if said aloud'),
                onTap: () => _open(context, null),
              ),
              for (final c in assistant.chats)
                ListTile(
                  leading: Icon(
                    c == assistant.current
                        ? Icons.chat_bubble
                        : Icons.chat_bubble_outline,
                    color: FrameColors.skyBlue,
                  ),
                  title: Text(
                    c.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    '${stampLabel(c.lastAt)} · ${c.turns.length} '
                    '${c.turns.length == 1 ? 'question' : 'questions'}'
                    '${c == assistant.current ? ' · current' : ''}',
                  ),
                  onTap: () => _open(context, c),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
