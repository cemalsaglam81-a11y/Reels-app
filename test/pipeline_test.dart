import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter_test/flutter_test.dart';
import 'package:reels_app/cluster.dart';
import 'package:reels_app/inpaint.dart';
import 'package:reels_app/looks.dart';
import 'package:reels_app/render.dart';
import 'package:reels_app/shot.dart';

Future<List<int>> center(ui.Image img) async {
  final d = (await img.toByteData(format: ui.ImageByteFormat.rawRgba))!;
  final i = (img.height ~/ 2 * img.width + img.width ~/ 2) * 4;
  return [d.getUint8(i), d.getUint8(i + 1), d.getUint8(i + 2)];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('shader: ayarsız görüntü aynı kalır, ayarlar ve LUT etki eder', () async {
    final data = Uint8List(64 * 48 * 4);
    for (var i = 0; i < data.length; i += 4) {
      data.setRange(i, i + 4, [180, 100, 60, 255]);
    }
    final src = await Source.from(await imageFromRgba(data, 64, 48));
    final same = await center(src.render(Edit()));
    expect(same[0], closeTo(180, 3));
    expect(same[1], closeTo(100, 3));
    expect(same[2], closeTo(60, 3));
    final bright = await center(src.render(Edit()..v['exposure'] = 60));
    expect(bright[0], greaterThan(200));
    final bw = await center(src.render(Edit()..lut = looks.indexWhere((l) => l.name == 'S/B klasik')));
    expect(bw[0], closeTo(bw[2], 2));
  });

  test('silme: gri zemindeki kırmızı kare kaybolur', () {
    const w = 200, h = 150;
    final rgba = Uint8List(w * h * 4);
    final mask = Uint8List(w * h);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final red = x >= 90 && x < 120 && y >= 60 && y < 90;
        rgba.setRange((y * w + x) * 4, (y * w + x) * 4 + 4,
            red ? [255, 0, 0, 255] : [120, 120, 120, 255]);
        if (x >= 85 && x < 125 && y >= 55 && y < 95) mask[y * w + x] = 1;
      }
    }
    final out = inpaint((rgba: rgba, mask: mask, w: w, h: h));
    final i = (75 * w + 105) * 4;
    expect(out[i], closeTo(120, 6));
    expect(out[i + 1], closeTo(120, 6));
  });

  test('arka plan saydam olur, özne kalır', () async {
    final data = Uint8List(64 * 48 * 4)..fillRange(0, 64 * 48 * 4, 200);
    final src = await Source.from(await imageFromRgba(data, 64, 48));
    final black = Uint8List(4 * 4 * 4);
    for (var i = 3; i < black.length; i += 4) {
      black[i] = 255;
    }
    src.mask = await imageFromRgba(black, 4, 4); // özne yok: her yer arka plan
    final out = src.render(Edit()..cut = 1);
    final d = (await out.toByteData(format: ui.ImageByteFormat.rawRgba))!;
    expect(d.getUint8((24 * 64 + 32) * 4 + 3), 0);
  });

  test('klasörleme: benzerler birleşir, aynı karedeki iki yüz ayrı kalır', () {
    final a = normalize([1, 0, 0]), b = normalize([0.9, 0.1, 0]), c = normalize([0, 1, 0]);
    expect(cluster([a, c, b], [-1, -1, -1], 0.6).map((g) => g.length), [2, 1]);
    expect(cluster([a, b], [5, 5], 0.6).length, 2);
  });

  test('küçük fotoğraf 4K kayıt için büyütülür', () async {
    final img = await imageFromRgba(Uint8List(64 * 48 * 4), 64, 48);
    final big = enlarge(img, 3840);
    expect([big.width, big.height], [3840, 2880]);
  });

  test('17 kareden en net 10 tanesi seçilir ve sıralanır', () {
    final list = [
      for (var i = 0; i < 17; i++)
        Shot('$i')
          ..detail = (i + 1) * 10.0
          ..light = 1
    ];
    rank(list);
    expect(list.where((s) => s.selected).length, 10);
    expect(list.first.path, '16');
    expect((list.first.score * 100).round(), 100);
    expect(list.take(10).every((s) => s.selected), true);
  });
}
