import 'dart:math' as math;
import 'dart:typed_data';

import '../services/glasses_lua.dart';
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
  /// timers and the radio to be late, well under Halo's 8 KB receive
  /// buffer, which drops what does not fit without a word.
  static const lead = Duration(milliseconds: 250);
  static const _tick = Duration(milliseconds: 20);

  /// Whether the glasses have a speaker the phone can feed.
  bool get available => link.connected && link.hasHaloAudio;

  int _playing = 0;
  bool _armed = false;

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
  /// as fast as it plays and [lead] ahead. True once it has all played;
  /// false if it could not start, the link went, or [stop] came first.
  Future<bool> play(Uint8List pcm, {int rate = speechRate}) async {
    if (!available || pcm.isEmpty) return false;
    final id = ++_playing;
    try {
      final arm = await lua.run("require('glaz_speaker').start_pcm($rate)");
      if (!arm.ok) return false;
    } catch (_) {
      return false;
    }
    if (id != _playing) return false;
    _armed = true;
    final bytesPerSecond = rate * 2;
    final ahead = bytesPerSecond * lead.inMicroseconds ~/ 1000000;
    final chunk = link.device?.maxDataLength ?? 200;
    final start = _now();
    int elapsed() => _now().difference(start).inMicroseconds;
    var sent = 0;
    while (true) {
      if (id != _playing || !link.connected) return false;
      final due = elapsed() * bytesPerSecond ~/ 1000000 + ahead;
      while (sent < pcm.length && sent < due) {
        final end = math.min(sent + chunk, pcm.length);
        await link.writeHaloAudio(pcm.sublist(sent, end));
        sent = end;
      }
      if (sent >= pcm.length) break;
      await _sleep(_tick);
    }
    // what is still in the glasses plays out before the speaker stops
    final length = pcm.length * 1000000 ~/ bytesPerSecond;
    while (elapsed() < length + lead.inMicroseconds) {
      if (id != _playing || !link.connected) return false;
      await _sleep(_tick);
    }
    if (id != _playing) return false;
    await _disarm();
    return true;
  }

  /// Stops what [play] plays, at once.
  Future<void> stop() async {
    _playing++;
    await _disarm();
  }

  Future<void> _disarm() async {
    if (!_armed) return;
    _armed = false;
    if (!link.connected) return;
    try {
      await lua.run("require('glaz_speaker').stop()");
    } catch (_) {}
  }
}
