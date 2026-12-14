// Saf Dart ses işleme: onarım, ton, sıkıştırma, LUFS ve sınırlayıcı.
import 'dart:math';
import 'dart:typed_data';

double db2lin(double db) => pow(10, db / 20).toDouble();

class Biquad {
  final double b0, b1, b2, a1, a2;
  double _z1 = 0, _z2 = 0;
  Biquad(this.b0, this.b1, this.b2, this.a1, this.a2);

  static Biquad _norm(double b0, double b1, double b2, double a0, double a1, double a2) =>
      Biquad(b0 / a0, b1 / a0, b2 / a0, a1 / a0, a2 / a0);

  static Biquad highPass(double fs, double f, [double q = 0.7071]) {
    final w = 2 * pi * f / fs, c = cos(w), al = sin(w) / (2 * q);
    return _norm((1 + c) / 2, -(1 + c), (1 + c) / 2, 1 + al, -2 * c, 1 - al);
  }

  static Biquad bandPass(double fs, double f, double q) {
    final w = 2 * pi * f / fs, c = cos(w), al = sin(w) / (2 * q);
    return _norm(al, 0, -al, 1 + al, -2 * c, 1 - al);
  }

  static Biquad peak(double fs, double f, double q, double gainDb) {
    final a = pow(10, gainDb / 40).toDouble();
    final w = 2 * pi * f / fs, c = cos(w), al = sin(w) / (2 * q);
    return _norm(1 + al * a, -2 * c, 1 - al * a, 1 + al / a, -2 * c, 1 - al / a);
  }

  static Biquad highShelf(double fs, double f, double gainDb) {
    final a = pow(10, gainDb / 40).toDouble();
    final w = 2 * pi * f / fs, c = cos(w);
    final s = 2 * sqrt(a) * sin(w) / 2 * sqrt2;
    return _norm(
      a * ((a + 1) + (a - 1) * c + s),
      -2 * a * ((a - 1) + (a + 1) * c),
      a * ((a + 1) + (a - 1) * c - s),
      (a + 1) - (a - 1) * c + s,
      2 * ((a - 1) - (a + 1) * c),
      (a + 1) - (a - 1) * c - s,
    );
  }

  double step(double x) {
    final y = b0 * x + _z1;
    _z1 = b1 * x - a1 * y + _z2;
    _z2 = b2 * x - a2 * y;
    return y;
  }

  void process(Float32List x) {
    for (var i = 0; i < x.length; i++) {
      x[i] = step(x[i]);
    }
  }
}

double peakOf(Float32List x) {
  var p = 0.0;
  for (final v in x) {
    if (v.abs() > p) p = v.abs();
  }
  return p;
}

void removeDc(Float32List x, int fs) => Biquad.highPass(fs.toDouble(), 20).process(x);

/// Kısa çıtırtı/tık sesleri: tahminden çok sapan örnekleri doldurur.
int declick(Float32List x, int fs) {
  final block = fs ~/ 50;
  var fixed = 0;
  final d = Float64List(x.length);
  for (var i = 2; i < x.length; i++) {
    d[i] = x[i] - 2 * x[i - 1] + x[i - 2];
  }
  for (var s = 2; s < x.length; s += block) {
    final e = min(s + block, x.length);
    final mags = [for (var i = s; i < e; i++) d[i].abs()]..sort();
    final limit = mags[mags.length ~/ 2] * 14 + 0.02;
    var i = s;
    while (i < e) {
      if (d[i].abs() > limit) {
        var last = i;
        for (var j = i + 1; j < min(i + 48, x.length); j++) {
          if (d[j].abs() > limit) last = j;
        }
        final a = max(0, i - 2), b = min(x.length - 1, last + 1);
        // Uzun süren sert bölümler (ünsüz patlamaları) korunur.
        if (b - a <= 40) {
          for (var k = a + 1; k < b; k++) {
            x[k] = x[a] + (x[b] - x[a]) * (k - a) / (b - a);
          }
          fixed++;
        }
        i = last + 3;
      } else {
        i++;
      }
    }
  }
  return fixed;
}

/// Patlamış (kırpılmış) tepeleri eğri ile yeniden kurar.
int declip(Float32List x) {
  final p = peakOf(x);
  if (p < 0.5) return 0;
  final th = p * 0.985;
  final runs = <List<int>>[];
  var i = 0;
  while (i < x.length) {
    if (x[i].abs() >= th) {
      var j = i;
      while (j + 1 < x.length && x[j + 1].abs() >= th && x[j + 1].sign == x[i].sign) {
        j++;
      }
      if (j - i >= 2) runs.add([i, j]);
      i = j + 1;
    } else {
      i++;
    }
  }
  if (runs.isEmpty) return 0;
  for (var k = 0; k < x.length; k++) {
    x[k] = x[k] * 0.6;
  }
  for (final r in runs) {
    final a = r[0] - 1, b = r[1] + 1;
    if (a < 1 || b >= x.length - 1) continue;
    final len = (b - a).toDouble();
    final y0 = x[a], y1 = x[b];
    final m0 = (x[a] - x[a - 1]) * len, m1 = (x[b + 1] - x[b]) * len;
    for (var k = a + 1; k < b; k++) {
      final t = (k - a) / len, t2 = t * t, t3 = t2 * t;
      final v = (2 * t3 - 3 * t2 + 1) * y0 +
          (t3 - 2 * t2 + t) * m0 +
          (-2 * t3 + 3 * t2) * y1 +
          (t3 - t2) * m1;
      x[k] = v.clamp(-1.0, 1.0);
    }
  }
  return runs.length;
}

/// Tonlama: uğultu kesme, kutu sesini azaltma, netlik ve parlaklık.
void tone(Float32List x, int fs, {required bool repair}) {
  final f = fs.toDouble();
  Biquad.highPass(f, 75).process(x);
  Biquad.highPass(f, 75).process(x);
  Biquad.peak(f, 300, 1.0, repair ? -3.5 : -2).process(x);
  Biquad.peak(f, 3500, 0.9, repair ? 3.5 : 2).process(x);
  Biquad.highShelf(f, 8500, repair ? 3.5 : 2).process(x);
}

/// Boğuk mikrofon: 2.5-6 kHz'den yumuşak harmonik üretip üst tizleri geri getirir.
void excite(Float32List x, int fs, [double amount = 0.18]) {
  final f = fs.toDouble();
  final band = Biquad.bandPass(f, 4000, 0.8);
  final hp = Biquad.highPass(f, 7000);
  for (var i = 0; i < x.length; i++) {
    final b = band.step(x[i]);
    final h = hp.step(b.abs() + 0.5 * _tanh(3 * b));
    x[i] = x[i] + amount * h;
  }
}

double _tanh(double v) {
  final e = exp(2 * v);
  return (e - 1) / (e + 1);
}

/// "S" seslerinin cızırtısını yumuşatır.
void deEss(Float32List x, int fs) {
  final band = Biquad.bandPass(fs.toDouble(), 6800, 1.6);
  final att = exp(-1 / (0.001 * fs)), rel = exp(-1 / (0.06 * fs));
  var env = 0.0, all = 0.0;
  for (var i = 0; i < x.length; i++) {
    final s = band.step(x[i]);
    final a = s.abs(), m = x[i].abs();
    env = a > env ? att * env + (1 - att) * a : rel * env + (1 - rel) * a;
    all = m > all ? att * all + (1 - att) * m : rel * all + (1 - rel) * m;
    final ratio = env / (all + 1e-9);
    if (ratio > 0.45 && env > 0.02) {
      x[i] = x[i] - s * min(0.6, (ratio - 0.45) * 1.5);
    }
  }
}

void compress(Float32List x, int fs, {double thresholdDb = -20, double ratio = 3}) {
  final att = exp(-1 / (0.008 * fs)), rel = exp(-1 / (0.15 * fs));
  var env = 0.0;
  for (var i = 0; i < x.length; i++) {
    final a = x[i].abs();
    env = a > env ? att * env + (1 - att) * a : rel * env + (1 - rel) * a;
    final db = 20 * log(env + 1e-9) / ln10;
    if (db > thresholdDb) {
      x[i] = x[i] * db2lin((thresholdDb - db) * (1 - 1 / ratio));
    }
  }
}

/// ITU-R BS.1770 bütünleşik ses yüksekliği (mono, 48 kHz).
double lufs(Float32List x, int fs) {
  final s1 = Biquad(1.53512485958697, -2.69169618940638, 1.19839281085285,
      -1.69065929318241, 0.73248077421585);
  final s2 = Biquad(1.0, -2.0, 1.0, -1.99004745483398, 0.99007225036621);
  final hop = fs ~/ 10;
  final parts = <double>[];
  var sum = 0.0, n = 0;
  for (var i = 0; i < x.length; i++) {
    final v = s2.step(s1.step(x[i]));
    sum += v * v;
    if (++n == hop) {
      parts.add(sum / hop);
      sum = 0;
      n = 0;
    }
  }
  final blocks = <double>[
    for (var i = 0; i + 3 < parts.length; i++)
      (parts[i] + parts[i + 1] + parts[i + 2] + parts[i + 3]) / 4
  ];
  if (blocks.isEmpty) blocks.add(parts.isEmpty ? sum / max(n, 1) : parts.reduce((a, b) => a + b) / parts.length);
  double loud(double p) => -0.691 + 10 * log(p + 1e-12) / ln10;
  double mean(Iterable<double> v) => v.isEmpty ? 0 : v.reduce((a, b) => a + b) / v.length;
  final gated = blocks.where((p) => loud(p) > -70).toList();
  if (gated.isEmpty) return -70;
  final rel = loud(mean(gated)) - 10;
  return loud(mean(gated.where((p) => loud(p) > rel)));
}

/// İleriye bakan tepe sınırlayıcı.
void limit(Float32List x, int fs, double ceilingDb) {
  final c = db2lin(ceilingDb);
  final look = max(1, fs ~/ 200);
  final rel = exp(-1 / (0.08 * fs));
  final gain = Float32List(x.length);
  var g = 1.0;
  for (var i = x.length - 1; i >= 0; i--) {
    final need = x[i].abs() > c ? c / x[i].abs() : 1.0;
    // Geriye doğru: tepeden önce kazanç yumuşakça iner.
    g = min(need, g + (1 - g) / look);
    gain[i] = g;
  }
  var h = 1.0;
  for (var i = 0; i < x.length; i++) {
    h = gain[i] < h ? gain[i] : rel * h + (1 - rel) * gain[i];
    x[i] = (x[i] * h).clamp(-c, c);
  }
}

void _gain(Float32List x, double db) {
  final g = db2lin(db);
  for (var i = 0; i < x.length; i++) {
    x[i] = x[i] * g;
  }
}

/// Gürültü temizlemeden sonraki stüdyo zinciri.
void master(Float32List x, int fs, {required bool repair, double target = -14}) {
  tone(x, fs, repair: repair);
  if (repair) excite(x, fs);
  deEss(x, fs);
  var l = lufs(x, fs);
  if (l <= -69) return; // sessiz kayıt yükseltilmez
  _gain(x, min(40.0, -18 - l));
  compress(x, fs, thresholdDb: -22, ratio: repair ? 3.5 : 2.5);
  for (var pass = 0; pass < 2; pass++) {
    l = lufs(x, fs);
    _gain(x, (target - l).clamp(-24.0, 24.0));
    limit(x, fs, -1.5);
  }
}

/// Parça parça model çıktısını yumuşak geçişle birleştirir.
void overlapAdd(Float32List out, Float32List part, int at, int fade) {
  final n = min(part.length, out.length - at);
  for (var i = 0; i < n; i++) {
    final w = (at > 0 && i < fade) ? i / fade : 1.0;
    out[at + i] = out[at + i] * (1 - w) + part[i] * w;
  }
}
