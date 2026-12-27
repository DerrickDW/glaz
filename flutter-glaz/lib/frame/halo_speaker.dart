import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import '../services/glasses_lua.dart';
import '../services/glaz_log.dart';
import 'link.dart';

/// PCM beep for Halo's speaker (16-bit LE mono). Used to exercise AUDIO RX
/// after `glaz_speaker.start_pcm` on the glasses.
Uint8List haloBeepPcm({int hz = 880, int ms = 200, int rate = 16000}) {
  final n = rate * ms ~/ 1000;
  final out = ByteData(n * 2);
  for (var i = 0; i < n; i++) {
    final sample = (32767 * 0.25 * math.sin(2 * math.pi * hz * i / rate))
        .round();
    out.setInt16(i * 2, sample, Endian.little);
  }
  return out.buffer.asUint8List();
}

/// The sound of a WAV file (what Android's text to speech writes) as 16-bit
/// LE mono PCM at [rate]: channels mixed, low-passed below the new Nyquist
/// and resampled. Null when it is not 16-bit PCM WAV.
Uint8List? pcmFromWav(Uint8List wav, int rate) {
  final b = ByteData.sublistView(wav);
  String tag(int at) => String.fromCharCodes(wav.sublist(at, at + 4));
  if (wav.length < 12 || tag(0) != 'RIFF' || tag(8) != 'WAVE') return null;
  int? channels, from, bits;
  var at = 12;
  while (at + 8 <= wav.length) {
    final id = tag(at);
    var size = b.getUint32(at + 4, Endian.little);
    final body = at + 8;
    if (id == 'fmt ' && body + 16 <= wav.length) {
      if (b.getUint16(body, Endian.little) != 1) return null; // not PCM
      channels = b.getUint16(body + 2, Endian.little);
      from = b.getUint32(body + 4, Endian.little);
      bits = b.getUint16(body + 14, Endian.little);
    } else if (id == 'data') {
      if (channels == null || from == null || bits != 16 || channels < 1) {
        return null;
      }
      // a writer that never went back to fill the size in leaves 0 or more
      if (size == 0 || body + size > wav.length) size = wav.length - body;
      final frames = size ~/ (2 * channels);
      final mono = Float64List(frames);
      for (var i = 0; i < frames; i++) {
        var sum = 0;
        for (var c = 0; c < channels; c++) {
          sum += b.getInt16(body + (i * channels + c) * 2, Endian.little);
        }
        mono[i] = sum / channels;
      }
      return _resample(mono, from, rate);
    }
    at = body + size + (size & 1);
  }
  return null;
}

/// Windowed-sinc resampling, cut off a little below the lower Nyquist.
Uint8List _resample(Float64List x, int from, int to) {
  final ratio = from / to;
  final n = (x.length / ratio).floor();
  final out = ByteData(n * 2);
  final cutoff = 0.9 * math.min(1.0, 1 / ratio); // of the input's Nyquist
  const zeros = 8; // zero crossings each side
  final half = (zeros / cutoff).ceil();
  for (var i = 0; i < n; i++) {
    final centre = i * ratio;
    final first = math.max(0, centre.floor() - half + 1);
    final last = math.min(x.length - 1, centre.floor() + half);
    var sum = 0.0;
    var weights = 0.0;
    for (var j = first; j <= last; j++) {
      final t = (j - centre) * cutoff;
      final sinc = t == 0 ? 1.0 : math.sin(math.pi * t) / (math.pi * t);
      final w = 0.5 + 0.5 * math.cos(math.pi * (j - centre) / (half + 1));
      sum += x[j] * sinc * w;
      weights += sinc * w;
    }
    final v = weights == 0 ? 0.0 : sum / weights;
    out.setInt16(i * 2, v.round().clamp(-32768, 32767), Endian.little);
  }
  return out.buffer.asUint8List();
}

/// Halo's speaker, fed by the phone over AUDIO RX (GATT `7a230005`, past the
/// Lua VM) after `glaz_speaker.start_pcm` on the glasses: the Remote's beep,
/// and the Assistant's answers read aloud ([play]).
/// Falls back to a Lua preset (`frame.sound`) when AUDIO RX is missing.
class HaloSpeaker {
  HaloSpeaker(
    this.link,
    this.lua, {
    DateTime Function()? now,
    Future<void> Function(Duration)? sleep,
  }) : _now = now ?? DateTime.now,
       _sleep = sleep ?? ((d) => Future.delayed(d));

  final FrameLink link;
  final GlassesLua lua;
  final DateTime Function() _now;
  final Future<void> Function(Duration) _sleep;

  /// The rate [play] is given speech at. Halo asks for a 30-50 ms
  /// connection interval, which carries 8 kHz PCM (16 KB/s) with room to
  /// spare and 16 kHz (32 KB/s) only just.
  static const speechRate = 8000;

  /// How far [play] keeps ahead of the speaker: enough for the phone's
  /// Bluetooth queue to stall (300 ms seen on a razr), under Halo's 8 KB
  /// receive buffer with a write to spare, which drops what does not fit
  /// without a word.
  static const lead = Duration(milliseconds: 400);
  static const _tick = Duration(milliseconds: 20);

  /// How often [play] asks the glasses what their speaker played: LE Audio
  /// can take it mid-stream (glaz_speaker.halo.lua).
  static const checkEvery = Duration(milliseconds: 500);

  /// Times in a row [play] starts the speaker again after it was taken
  /// with nothing played in between, before it gives up. On firmware
  /// before 0.8.28, which cannot keep LE Audio from it, the speaker is
  /// taken at every one of Android's tries, and each restart plays some.
  static const restarts = 5;

  /// Restarts of one [play] at most, played in between or not.
  static const maxRestarts = 60;

  /// Whether the glasses have a speaker the phone can feed.
  bool get available => link.connected && link.hasHaloAudio;

  /// Why the last [play] could not start the speaker; null if it could.
  String? startError;

  int _playing = 0;
  bool _armed = false;

  /// The speaker stopped, and LE Audio given its speaker back, when the
  /// glasses connect again after a [play] the link cut short.
  void attach() => link.onConnected.add(_disarm);

  /// Plays a short tone on the glasses. Throws if Lua fails.
  Future<void> beep() async {
    if (!link.connected || link.model.name != 'halo') {
      throw Exception('Halo is not connected.');
    }
    if (link.hasHaloAudio) {
      final arm = await lua.run("require('glaz_speaker').start_pcm()");
      if (!arm.ok) throw Exception(arm.text);
      final pcm = haloBeepPcm();
      final mtu = link.device?.maxDataLength ?? 200;
      for (var i = 0; i < pcm.length; i += mtu) {
        final end = math.min(i + mtu, pcm.length);
        await link.writeHaloAudio(pcm.sublist(i, end));
      }
      await lua.run("require('glaz_speaker').stop()");
      return;
    }
    final sfx = await lua.run("return require('glaz_speaker').sfx('jump')");
    if (!sfx.ok) throw Exception(sfx.text);
  }

  /// Plays [pcm] (16-bit LE mono at [rate]) on the glasses' speaker, sent
  /// as fast as it plays and [lead] ahead. Every [checkEvery] it asks what
  /// the speaker played; one that could not play (LE Audio took it) is
  /// started again, and the sound goes on from where it stopped. True once
  /// it has all played; false if it could not start ([startError]), the
  /// link went, or [stop] came first.
  Future<bool> play(Uint8List pcm, {int rate = speechRate}) async {
    startError = null;
    if (!available || pcm.isEmpty) return false;
    final id = ++_playing;
    try {
      final arm = await lua.run("require('glaz_speaker').start_pcm($rate)");
      if (!arm.ok) {
        startError = arm.text;
        return false;
      }
    } catch (e) {
      startError = '$e';
      return false;
    }
    if (id != _playing) return false;
    _armed = true;
    final bytesPerSecond = rate * 2;
    final ahead = bytesPerSecond * lead.inMicroseconds ~/ 1000000;
    final chunk = link.device?.maxDataLength ?? 200;
    // base: where in pcm the stream, as last started, began
    var base = 0, sent = 0, stream = 0;
    var idle = 0, restarted = 0; // in a row with nothing played, in all
    var start = _now();
    int elapsed() => _now().difference(start).inMicroseconds;
    var nextCheck = checkEvery.inMicroseconds;
    var asking = false;
    String? seen;
    while (true) {
      if (id != _playing || !link.connected) return false;
      final failed = _failed(seen);
      seen = null;
      if (failed && idle < restarts && restarted < maxRestarts) {
        restarted++;
        final at = await _restart();
        if (id != _playing || !link.connected) return false;
        if (at == null) {
          glazLog(
            LogKind.assistant,
            "the glasses' speaker would not start again",
          );
          await _disarm();
          return false;
        }
        idle = at > 0 ? 0 : idle + 1;
        base = math.min(pcm.length, base + at) & ~1;
        sent = base;
        stream++;
        start = _now();
        nextCheck = checkEvery.inMicroseconds;
        glazLog(
          LogKind.assistant,
          "the glasses' speaker was taken (LE Audio?): started again "
          'at ${base * 1000 ~/ bytesPerSecond} ms',
        );
      }
      final due = base + elapsed() * bytesPerSecond ~/ 1000000 + ahead;
      while (sent < pcm.length && sent < due) {
        final end = math.min(sent + chunk, pcm.length);
        await link.writeHaloAudio(pcm.sublist(sent, end));
        sent = end;
      }
      final length = (pcm.length - base) * 1000000 ~/ bytesPerSecond;
      if (sent >= pcm.length && elapsed() >= length + lead.inMicroseconds) {
        break;
      }
      if (!asking && elapsed() >= nextCheck) {
        asking = true;
        nextCheck = elapsed() + checkEvery.inMicroseconds;
        final asked = stream;
        unawaited(
          lua
              .run("print(require('glaz_speaker').played())")
              .then(
                (a) => a.ok && asked == stream ? a.text : null,
                onError: (_) => null,
              )
              .then((t) {
                seen = t;
                asking = false;
              }),
        );
      }
      await _sleep(_tick);
    }
    if (id != _playing) return false;
    await _disarm();
    return true;
  }

  /// Whether `played()`'s answer says the speaker could not play some of it.
  static bool _failed(String? played) {
    final p = played?.trim().split(RegExp(r'\s+'));
    if (p == null || p.length != 2) return false;
    return (int.tryParse(p[1]) ?? 0) > 0;
  }

  /// Starts the stream again; what it had played, in bytes; null if the
  /// speaker would not start.
  Future<int?> _restart() async {
    try {
      final a = await lua.run("return require('glaz_speaker').restart()");
      return a.ok ? int.tryParse(a.text.trim()) ?? 0 : null;
    } catch (_) {
      return null;
    }
  }

  /// Stops what [play] plays, at once.
  Future<void> stop() async {
    _playing++;
    await _disarm();
  }

  /// The speaker stopped, LE Audio's back; while the link is down, kept
  /// for when it is up again ([attach]).
  Future<void> _disarm() async {
    if (!_armed || !link.connected) return;
    _armed = false;
    try {
      await lua.run("require('glaz_speaker').stop()");
    } catch (_) {}
  }
}
