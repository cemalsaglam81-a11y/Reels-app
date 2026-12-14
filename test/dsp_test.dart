import 'dart:math';
import 'dart:typed_data';

import 'package:cemoxsound/dsp.dart';
import 'package:flutter_test/flutter_test.dart';

Float32List sine(double amp, [double f = 1000, int n = 48000 * 3]) =>
    Float32List.fromList([for (var i = 0; i < n; i++) amp * sin(2 * pi * f * i / 48000)]);

void main() {
  test('LUFS ölçümü', () {
    // Tam ölçekli 1 kHz mono sinüs yaklaşık -3 LUFS'tur.
    expect(lufs(sine(1), 48000), closeTo(-3.0, 0.2));
  });

  test('master hedef seviyeye yakın ve tepe sınırında', () {
    final x = sine(0.02, 440);
    master(x, 48000, repair: true);
    expect(lufs(x, 48000), closeTo(-14, 1.5));
    expect(peakOf(x), lessThanOrEqualTo(db2lin(-1.5) + 1e-4));
  });

  test('kırpılmış tepeler onarılır', () {
    final x = sine(1.5, 200);
    for (var i = 0; i < x.length; i++) {
      x[i] = x[i].clamp(-1.0, 1.0);
    }
    expect(declip(x), greaterThan(100));
    expect(peakOf(x), greaterThan(0.65));
  });

  test('tık sesi temizlenir', () {
    final x = sine(0.1, 200);
    x[5000] = 0.9;
    declick(x, 48000);
    expect(x[5000].abs(), lessThan(0.2));
  });
}
