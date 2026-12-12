import 'package:flutter_test/flutter_test.dart';

import 'package:glaz/frame/halo_speaker.dart';

void main() {
  test('a beep is 16-bit LE mono PCM of the asked length', () {
    final pcm = haloBeepPcm(hz: 440, ms: 100, rate: 8000);
    expect(pcm.length, 8000 * 100 ~/ 1000 * 2);
    // not silent
    expect(pcm.any((b) => b != 0), isTrue);
  });
}
