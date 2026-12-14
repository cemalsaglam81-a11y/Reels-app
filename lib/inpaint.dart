import 'dart:math';
import 'dart:typed_data';

/// Nesne silme: işaretli pikselleri çevredeki benzer dokularla doldurur
/// (çok ölçekli PatchMatch). [rgba] yerinde değiştirilmez, kopyası döner.
Uint8List inpaint(({Uint8List rgba, Uint8List mask, int w, int h}) a) {
  final w = a.w, h = a.h, mask = a.mask;
  var x0 = w, y0 = h, x1 = -1, y1 = -1;
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      if (mask[y * w + x] == 0) continue;
      x0 = min(x0, x);
      y0 = min(y0, y);
      x1 = max(x1, x);
      y1 = max(y1, y);
    }
  }
  final out = Uint8List.fromList(a.rgba);
  if (x1 < 0) return out;
  final pad = max(48, max(x1 - x0, y1 - y0));
  x0 = max(0, x0 - pad);
  y0 = max(0, y0 - pad);
  x1 = min(w - 1, x1 + pad);
  y1 = min(h - 1, y1 + pad);
  final cw = x1 - x0 + 1, ch = y1 - y0 + 1;
  final k = min(1.0, 360 / max(cw, ch));
  final sw = max(8, (cw * k).round()), sh = max(8, (ch * k).round());

  final img = Float32List(sw * sh * 3);
  final hole = Uint8List(sw * sh);
  for (var y = 0; y < sh; y++) {
    for (var x = 0; x < sw; x++) {
      final fx = x0 + (x * cw / sw).floor(), fy = y0 + (y * ch / sh).floor();
      final ex = x0 + ((x + 1) * cw / sw).ceil(), ey = y0 + ((y + 1) * ch / sh).ceil();
      var r = 0.0, g = 0.0, b = 0.0;
      var n = 0;
      for (var yy = fy; yy < min(ey, h); yy++) {
        for (var xx = fx; xx < min(ex, w); xx++) {
          if (mask[yy * w + xx] != 0) hole[y * sw + x] = 1;
          final i = (yy * w + xx) * 4;
          r += a.rgba[i];
          g += a.rgba[i + 1];
          b += a.rgba[i + 2];
          n++;
        }
      }
      img[(y * sw + x) * 3] = r / n;
      img[(y * sw + x) * 3 + 1] = g / n;
      img[(y * sw + x) * 3 + 2] = b / n;
    }
  }

  _fill(img, hole, sw, sh);

  // Sonucu tam boyutta yalnızca silinen piksellere yaz.
  for (var y = y0; y <= y1; y++) {
    for (var x = x0; x <= x1; x++) {
      if (mask[y * w + x] == 0) continue;
      final u = ((x - x0 + .5) * sw / cw - .5).clamp(0.0, sw - 1.0);
      final v = ((y - y0 + .5) * sh / ch - .5).clamp(0.0, sh - 1.0);
      final ix = min(u.floor(), sw - 2), iy = min(v.floor(), sh - 2);
      final dx = u - ix, dy = v - iy;
      for (var c = 0; c < 3; c++) {
        double p(int xx, int yy) => img[(yy * sw + xx) * 3 + c];
        final top = p(ix, iy) * (1 - dx) + p(ix + 1, iy) * dx;
        final bot = p(ix, iy + 1) * (1 - dx) + p(ix + 1, iy + 1) * dx;
        out[(y * w + x) * 4 + c] = (top * (1 - dy) + bot * dy).round();
      }
    }
  }
  return out;
}

const _r = 3; // yama yarıçapı

void _fill(Float32List img, Uint8List hole, int w, int h) {
  // Küçük ölçekte başla, sonucu büyüğe taşı.
  if (min(w, h) > 48) {
    final sw = w ~/ 2, sh = h ~/ 2;
    final small = Float32List(sw * sh * 3);
    final sHole = Uint8List(sw * sh);
    for (var y = 0; y < sh; y++) {
      for (var x = 0; x < sw; x++) {
        for (var c = 0; c < 3; c++) {
          var s = 0.0;
          for (var j = 0; j < 4; j++) {
            s += img[((y * 2 + (j >> 1)) * w + x * 2 + (j & 1)) * 3 + c];
          }
          small[(y * sw + x) * 3 + c] = s / 4;
        }
        for (var j = 0; j < 4; j++) {
          if (hole[(y * 2 + (j >> 1)) * w + x * 2 + (j & 1)] != 0) {
            sHole[y * sw + x] = 1;
          }
        }
      }
    }
    _fill(small, sHole, sw, sh);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        if (hole[y * w + x] == 0) continue;
        final sy = min(y ~/ 2, sh - 1), sx = min(x ~/ 2, sw - 1);
        final s = (sy * sw + sx) * 3;
        for (var c = 0; c < 3; c++) {
          img[(y * w + x) * 3 + c] = small[s + c];
        }
      }
    }
  } else {
    _onion(img, hole, w, h);
  }
  _patchMatch(img, hole, w, h);
}

/// İlk tahmin: deliği kenardan içe doğru ortalama renkle doldur.
void _onion(Float32List img, Uint8List hole, int w, int h) {
  final todo = Uint8List.fromList(hole);
  var changed = true;
  while (changed) {
    changed = false;
    final done = <int>[];
    for (var p = 0; p < w * h; p++) {
      if (todo[p] == 0) continue;
      final x = p % w, y = p ~/ w;
      var n = 0;
      var r = 0.0, g = 0.0, b = 0.0;
      for (final q in [
        if (x > 0) p - 1,
        if (x < w - 1) p + 1,
        if (y > 0) p - w,
        if (y < h - 1) p + w,
      ]) {
        if (todo[q] != 0) continue;
        r += img[q * 3];
        g += img[q * 3 + 1];
        b += img[q * 3 + 2];
        n++;
      }
      if (n == 0) continue;
      img[p * 3] = r / n;
      img[p * 3 + 1] = g / n;
      img[p * 3 + 2] = b / n;
      done.add(p);
    }
    for (final p in done) {
      todo[p] = 0;
      changed = true;
    }
  }
}

void _patchMatch(Float32List img, Uint8List hole, int w, int h) {
  // Kaynak olabilecek merkezler: yaması deliğe değmeyen pikseller.
  final ok = Uint8List(w * h);
  final sources = <int>[];
  for (var y = _r; y < h - _r; y++) {
    for (var x = _r; x < w - _r; x++) {
      var clean = true;
      for (var j = -_r; j <= _r && clean; j++) {
        for (var i = -_r; i <= _r; i++) {
          if (hole[(y + j) * w + x + i] != 0) {
            clean = false;
            break;
          }
        }
      }
      if (clean) {
        ok[y * w + x] = 1;
        sources.add(y * w + x);
      }
    }
  }
  if (sources.isEmpty) return;

  // Yaması deliğe değen hedefler.
  final targets = <int>[];
  for (var p = 0; p < w * h; p++) {
    final x = p % w, y = p ~/ w;
    var near = false;
    for (var j = -_r; j <= _r && !near; j++) {
      for (var i = -_r; i <= _r; i++) {
        final xx = x + i, yy = y + j;
        if (xx >= 0 && yy >= 0 && xx < w && yy < h && hole[yy * w + xx] != 0) {
          near = true;
          break;
        }
      }
    }
    if (near) targets.add(p);
  }

  final rnd = Random(7);
  final nnf = Int32List(w * h);
  final dist = Float64List(w * h);

  double cost(int t, int s, double limit) {
    final tx = t % w, ty = t ~/ w;
    var sum = 0.0;
    var n = 0;
    for (var j = -_r; j <= _r; j++) {
      final yy = ty + j;
      if (yy < 0 || yy >= h) continue;
      for (var i = -_r; i <= _r; i++) {
        final xx = tx + i;
        if (xx < 0 || xx >= w) continue;
        final a = (yy * w + xx) * 3, b = (s + j * w + i) * 3;
        final dr = img[a] - img[b], dg = img[a + 1] - img[b + 1], db = img[a + 2] - img[b + 2];
        sum += dr * dr + dg * dg + db * db;
        n++;
      }
      if (sum > limit * 49) return double.infinity;
    }
    return sum / n;
  }

  void tryAt(int t, int s) {
    if (s < 0 || s >= w * h || ok[s] == 0) return;
    final d = cost(t, s, dist[t]);
    if (d < dist[t]) {
      dist[t] = d;
      nnf[t] = s;
    }
  }

  for (final t in targets) {
    nnf[t] = sources[rnd.nextInt(sources.length)];
    dist[t] = cost(t, nnf[t], double.infinity);
  }

  for (var em = 0; em < 5; em++) {
    for (final t in targets) {
      dist[t] = cost(t, nnf[t], double.infinity);
    }
    for (var it = 0; it < 3; it++) {
      final back = it.isOdd;
      for (var k = 0; k < targets.length; k++) {
        final t = targets[back ? targets.length - 1 - k : k];
        final d = back ? -1 : 1;
        final x = t % w, y = t ~/ w;
        if (x - d >= 0 && x - d < w && nnf[t - d] != 0) tryAt(t, nnf[t - d] + d);
        if (y - d >= 0 && y - d < h && nnf[t - d * w] != 0) {
          tryAt(t, nnf[t - d * w] + d * w);
        }
        for (var rad = max(w, h); rad >= 1; rad ~/= 2) {
          final sx = nnf[t] % w + rnd.nextInt(rad * 2 + 1) - rad;
          final sy = nnf[t] ~/ w + rnd.nextInt(rad * 2 + 1) - rad;
          if (sx >= 0 && sy >= 0 && sx < w && sy < h) tryAt(t, sy * w + sx);
        }
      }
    }
    // Oylama: her delik pikseli, onu kaplayan yamaların ağırlıklı ortalaması.
    final acc = Float64List(w * h * 4);
    for (final t in targets) {
      final tx = t % w, ty = t ~/ w, s = nnf[t];
      final weight = 1 / (1 + dist[t] * dist[t] / 10000);
      for (var j = -_r; j <= _r; j++) {
        for (var i = -_r; i <= _r; i++) {
          final xx = tx + i, yy = ty + j;
          if (xx < 0 || yy < 0 || xx >= w || yy >= h) continue;
          final p = yy * w + xx;
          if (hole[p] == 0) continue;
          final q = (s + j * w + i) * 3;
          acc[p * 4] += img[q] * weight;
          acc[p * 4 + 1] += img[q + 1] * weight;
          acc[p * 4 + 2] += img[q + 2] * weight;
          acc[p * 4 + 3] += weight;
        }
      }
    }
    for (var p = 0; p < w * h; p++) {
      if (hole[p] == 0 || acc[p * 4 + 3] == 0) continue;
      for (var c = 0; c < 3; c++) {
        img[p * 3 + c] = acc[p * 4 + c] / acc[p * 4 + 3];
      }
    }
  }
}
