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
    final sample =
        (32767 * 0.25 * math.sin(2 * math.pi * hz * i / rate)).round();
    out.setInt16(i * 2, sample, Endian.little);
  }
  return out.buffer.asUint8List();
}

/// Arms Halo's speaker, streams a short beep over AUDIO RX, then stops.
/// Falls back to a Lua preset (`frame.sound`) when AUDIO RX is missing.
class HaloSpeaker {
  HaloSpeaker(this.link, this.lua);

  final FrameLink link;
  final GlassesLua lua;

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
}
