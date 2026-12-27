import 'dart:io';

import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import 'package:video_player/video_player.dart';

import '../services/services.dart';
import '../services/videos.dart';
import '../theme.dart';
import 'photos_screen.dart' show dayLabel;

String _two(int n) => n.toString().padLeft(2, '0');

String _clock(Duration d) {
  final s = d.inSeconds;
  return '${s ~/ 60}:${_two(s % 60)}';
}

String clipsLabel(int n) => n == 1 ? '1 clip' : '$n clips';

/// The Photos tab's way to the clips: how many, or the one coming in.
class VideosTile extends StatefulWidget {
  const VideosTile({super.key});

  @override
  State<VideosTile> createState() => _VideosTileState();
}

class _VideosTileState extends State<VideosTile> {
  VideoService get _videos => Services.instance.videos;
  late Future<List<VideoClip>> _clips = _read();

  Future<List<VideoClip>> _read() =>
      _videos.store.list(except: _videos.incoming);

  @override
  void initState() {
    super.initState();
    _videos.store.addListener(_reread);
  }

  @override
  void dispose() {
    _videos.store.removeListener(_reread);
    super.dispose();
  }

  void _reread() {
    if (mounted) setState(() => _clips = _read());
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _videos,
      builder: (context, _) => FutureBuilder<List<VideoClip>>(
        future: _clips,
        builder: (context, snap) {
          final n = snap.data?.length ?? 0;
          final recording = _videos.recording;
          return Card(
            margin: const EdgeInsets.only(top: 16),
            clipBehavior: Clip.antiAlias,
            child: ListTile(
              leading: Badge(
                isLabelVisible: recording,
                backgroundColor: FrameColors.red,
                child: const Icon(Icons.videocam, color: FrameColors.skyBlue),
              ),
              title: const Text('Videos'),
              subtitle: Text(
                recording
                    ? 'Recording: ${_videos.frames} frames'
                    : n == 0
                    ? "From Halo's Video"
                    : clipsLabel(n),
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const VideosScreen()),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// The clips from Halo's Video, newest first, by day: MP4s, and any kept
/// as frames where no MP4 could be made. Tap one to play it.
class VideosScreen extends StatefulWidget {
  const VideosScreen({super.key});

  @override
  State<VideosScreen> createState() => _VideosScreenState();
}

class _VideosScreenState extends State<VideosScreen> {
  VideoService get _videos => Services.instance.videos;
  late Future<List<VideoClip>> _clips = _read();
  late final Listenable _changes = Listenable.merge([_videos, _videos.store]);

  // share_plus shares no files on Linux
  static final _canShare = !Platform.isLinux;

  Future<List<VideoClip>> _read() =>
      _videos.store.list(except: _videos.incoming);

  @override
  void initState() {
    super.initState();
    _changes.addListener(_reread);
  }

  @override
  void dispose() {
    _changes.removeListener(_reread);
    super.dispose();
  }

  void _reread() {
    if (mounted) setState(() => _clips = _read());
  }

  Future<void> _play(VideoClip c) async {
    final file = c.file;
    if (file == null) return;
    if (Platform.isAndroid || Platform.isIOS) {
      await Navigator.of(context)
          .push(MaterialPageRoute<void>(builder: (_) => VideoViewer(c)));
    } else if (Platform.isLinux) {
      // video_player has no Linux player: the desktop's own
      await Process.start('xdg-open', [file.path]);
    }
  }

  Future<void> _share(VideoClip c) async {
    final file = c.file;
    if (file == null) return;
    final box = context.findRenderObject() as RenderBox?;
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path, mimeType: 'video/mp4')],
        sharePositionOrigin: box == null
            ? null
            : box.localToGlobal(Offset.zero) & box.size,
      ),
    );
  }

  Future<void> _delete(VideoClip c) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete video?'),
        content: Text(clipName(c.at)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok == true) await _videos.store.delete(c);
  }

  Future<void> _make(VideoClip c) async {
    final messenger = ScaffoldMessenger.of(context);
    if (!await _videos.remake(c)) {
      messenger.showSnackBar(
        const SnackBar(content: Text('No MP4 made; the frames are kept.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('VIDEOS')),
      body: SafeArea(
        top: false,
        child: FutureBuilder<List<VideoClip>>(
          future: _clips,
          builder: (context, snap) {
            final clips = snap.data;
            if (clips == null) return const SizedBox.shrink();
            final now = DateTime.now();
            final children = <Widget>[
              if (_videos.recording)
                _Status(
                  Icons.fiber_manual_record,
                  FrameColors.red,
                  'Recording: ${_videos.frames} frames',
                ),
              if (_videos.making > 0)
                const _Status(
                  Icons.movie_creation_outlined,
                  FrameColors.skyBlue,
                  'Making the MP4...',
                  busy: true,
                ),
            ];
            DateTime? day;
            for (final c in clips) {
              final d = DateTime(c.at.year, c.at.month, c.at.day);
              if (d != day) {
                day = d;
                children.add(_DayHeader(dayLabel(d, now)));
              }
              children.add(_card(context, c));
            }
            if (clips.isEmpty && !_videos.recording) {
              children.add(const _Empty());
            }
            return ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              children: children,
            );
          },
        ),
      ),
    );
  }

  Widget _card(BuildContext context, VideoClip c) {
    final scheme = Theme.of(context).colorScheme;
    final length = c.length;
    final t = c.at;
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        contentPadding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
        leading: ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: _Poster(_videos.store.poster(c.at), made: c.made),
        ),
        title: Text('${_two(t.hour)}:${_two(t.minute)}:${_two(t.second)}'),
        subtitle: Text(
          [
            if (length != null) _clock(length),
            if (!c.made) '${c.count} frames, no MP4 yet',
          ].join(', '),
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!c.made && _videos.maker != null)
              IconButton(
                tooltip: 'Make MP4',
                icon: Icon(
                  Icons.movie_creation_outlined,
                  color: scheme.primary,
                ),
                onPressed: _videos.making > 0 ? null : () => _make(c),
              ),
            if (c.made && _canShare)
              IconButton(
                tooltip: 'Share',
                icon: Icon(
                  Icons.share_outlined,
                  color: scheme.onSurfaceVariant,
                ),
                onPressed: () => _share(c),
              ),
            IconButton(
              tooltip: 'Delete',
              icon: Icon(Icons.delete_outline, color: scheme.onSurfaceVariant),
              onPressed: () => _delete(c),
            ),
          ],
        ),
        onTap: c.made ? () => _play(c) : null,
      ),
    );
  }
}

/// A clip's first frame, or an icon where there is none.
class _Poster extends StatelessWidget {
  const _Poster(this.file, {required this.made});
  final File file;
  final bool made;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final none = Container(
      width: 56,
      height: 56,
      color: scheme.surfaceContainerHighest,
      child: Icon(
        made ? Icons.movie_outlined : Icons.burst_mode,
        color: scheme.onSurfaceVariant,
      ),
    );
    return Stack(
      alignment: Alignment.center,
      children: [
        Image.file(
          file,
          width: 56,
          height: 56,
          fit: BoxFit.cover,
          cacheWidth: 140,
          errorBuilder: (_, _, _) => none,
        ),
        if (made) const Icon(Icons.play_circle_outline, color: Colors.white70),
      ],
    );
  }
}

class _Status extends StatelessWidget {
  const _Status(this.icon, this.color, this.text, {this.busy = false});
  final IconData icon;
  final Color color;
  final String text;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Column(
        children: [
          ListTile(
            leading: Icon(icon, color: color),
            title: Text(text),
          ),
          if (busy) const LinearProgressIndicator(),
        ],
      ),
    );
  }
}

class _DayHeader extends StatelessWidget {
  const _DayHeader(this.label);
  final String label;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 16, 4, 8),
      child: Text(
        label,
        style: Theme.of(context).textTheme.titleSmall
            ?.copyWith(color: scheme.primary),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.videocam_outlined,
              size: 48,
              color: scheme.onSurfaceVariant,
            ),
            const SizedBox(height: 12),
            Text(
              'No videos yet.\nOpen Apps > Video on Halo and tap to '
              'record; tap again to stop.',
              textAlign: TextAlign.center,
              style: TextStyle(color: scheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}

/// One clip, played in the app; a tap pauses and plays again.
class VideoViewer extends StatefulWidget {
  const VideoViewer(this.clip, {super.key});
  final VideoClip clip;

  @override
  State<VideoViewer> createState() => _VideoViewerState();
}

class _VideoViewerState extends State<VideoViewer> {
  late final VideoPlayerController _player = VideoPlayerController.file(
    widget.clip.file!,
  );
  late final Future<void> _ready = _player.initialize().then((_) {
    _player.setLooping(true);
    return _player.play();
  });

  @override
  void dispose() {
    _player.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(clipName(widget.clip.at)),
      ),
      body: FutureBuilder<void>(
        future: _ready,
        builder: (context, snap) {
          if (snap.hasError) {
            return Center(
              child: Text(
                'Cannot play it here: ${snap.error}',
                style: const TextStyle(color: Colors.white70),
              ),
            );
          }
          if (snap.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          return GestureDetector(
            onTap: () => setState(() {
              _player.value.isPlaying ? _player.pause() : _player.play();
            }),
            child: Column(
              children: [
                Expanded(
                  child: Center(
                    child: AspectRatio(
                      aspectRatio: _player.value.aspectRatio,
                      child: VideoPlayer(_player),
                    ),
                  ),
                ),
                VideoProgressIndicator(_player, allowScrubbing: true),
              ],
            ),
          );
        },
      ),
    );
  }
}
