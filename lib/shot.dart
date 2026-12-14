import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;
import 'package:gal/gal.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'render.dart';

class Shot {
  Shot(this.path);
  final String path;
  String? erased; // nesne silinmiş kopya (döndürme uygulanmış)
  int faces = 0;
  double eyes = 1; // 1 = gözler açık
  double smile = 0;
  double detail = 0; // ham netlik değeri
  double sharp = 0; // gruptaki en nete göre 0-1
  double score = 0;
  bool closed = false;
  bool selected = false;
  int turns = 0; // saat yönünde çeyrek dönüş
  final Edit edit = Edit();
  ui.Image? thumb; // düzenlenmiş küçük önizleme
  ui.Image? mask; // özne maskesi (bulunan ya da elle düzeltilen)

  void forgetMask() {
    mask?.dispose();
    mask = null;
  }

  Future<ui.Image> load(int maxSide) =>
      erased != null ? loadImage(erased!, 0, maxSide) : loadImage(path, turns, maxSide);

  Future<Source> source(int maxSide) async {
    final s = await Source.from(await load(maxSide));
    s.mask = mask?.clone();
    if (edit.needsMask) await findMask(s);
    return s;
  }

  Future<bool> findMask(Source s) async {
    final found = await s.findSubject();
    if (found) mask ??= s.mask!.clone();
    return found;
  }

  Future<ui.Image> rendered(int maxSide) async {
    final s = await source(maxSide);
    final out = s.render(edit);
    s.dispose();
    return out;
  }

  Future<void> refreshThumb() async {
    final old = thumb;
    thumb = edit.changed || erased != null ? await rendered(600) : null;
    old?.dispose();
  }

  Future<void> save({String? album}) async {
    if (!await Gal.hasAccess(toAlbum: album != null)) {
      await Gal.requestAccess(toAlbum: album != null);
    }
    final out = await rendered(4096);
    final data = await out.toByteData(format: ui.ImageByteFormat.png);
    out.dispose();
    await Gal.putImageBytes(data!.buffer.asUint8List(), album: album);
  }
}

Future<void> analyze(Shot s, FaceDetector detector) async {
  final temp = File('${Directory.systemTemp.path}/analiz.png');
  var faces = <Face>[];
  var w = 0, h = 0;
  late List<int> px;
  // İlk geçişte yüz yan yatıksa fotoğrafı çevirip bir daha incele.
  for (var pass = 0; pass < 2; pass++) {
    final img = await loadImage(s.path, s.turns, 1280);
    w = img.width;
    h = img.height;
    final png = await img.toByteData(format: ui.ImageByteFormat.png);
    final raw = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
    img.dispose();
    await temp.writeAsBytes(png!.buffer.asUint8List(), flush: true);
    faces = await detector.processImage(InputImage.fromFilePath(temp.path));
    px = raw!.buffer.asUint8List();
    if (pass > 0 || faces.isEmpty) break;
    // En büyük yüzün açısı. Baş aşağı pozlar (cimnastik) çevrilmez.
    double area(Face f) => f.boundingBox.width * f.boundingBox.height;
    final main = faces.reduce((a, b) => area(a) >= area(b) ? a : b);
    final roll = main.headEulerAngleZ ?? 0;
    if (roll.abs() < 60 || roll.abs() > 120) break;
    s.turns = roll > 0 ? 1 : 3;
  }

  s.faces = faces.length;
  if (faces.isEmpty) {
    s.detail = _laplacian(px, w, h, ui.Rect.fromLTWH(0, 0, w * 1.0, h * 1.0));
    return;
  }
  var eyes = 0.0, smile = 0.0, detail = 0.0;
  for (final f in faces) {
    final open = min(f.leftEyeOpenProbability ?? 1.0, f.rightEyeOpenProbability ?? 1.0);
    if (open < 0.4) s.closed = true;
    eyes += open;
    smile += f.smilingProbability ?? 0;
    detail = max(detail, _laplacian(px, w, h, f.boundingBox));
  }
  s.eyes = eyes / faces.length;
  s.smile = smile / faces.length;
  s.detail = detail;
}

/// Laplacian varyansı: yüksek değer daha net görüntü demek.
double _laplacian(List<int> p, int w, int h, ui.Rect r) {
  final x0 = max(1, r.left.floor()), x1 = min(w - 1, r.right.ceil());
  final y0 = max(1, r.top.floor()), y1 = min(h - 1, r.bottom.ceil());
  int gray(int x, int y) {
    final i = (y * w + x) * 4;
    return (p[i] * 3 + p[i + 1] * 6 + p[i + 2]) ~/ 10;
  }

  var n = 0;
  var sum = 0.0, sq = 0.0;
  for (var y = y0; y < y1; y++) {
    for (var x = x0; x < x1; x++) {
      final v = 4 * gray(x, y) - gray(x - 1, y) - gray(x + 1, y) - gray(x, y - 1) - gray(x, y + 1);
      sum += v;
      sq += v * v;
      n++;
    }
  }
  if (n == 0) return 0;
  final mean = sum / n;
  return sq / n - mean * mean;
}

/// Puanlar, sıralar ve en iyi [count] kareyi seçer.
void rank(List<Shot> list, {int count = 10}) {
  // Yüzlü ve yüzsüz kareler kendi içinde karşılaştırılır.
  for (final group in [list.where((s) => s.faces > 0), list.where((s) => s.faces == 0)]) {
    final top = group.fold(0.0, (m, s) => max(m, s.detail));
    for (final s in group) {
      s.sharp = top == 0 ? 0 : sqrt(s.detail / top);
      s.score = s.faces > 0 ? 0.45 * s.sharp + 0.4 * s.eyes + 0.15 * s.smile : 0.6 * s.sharp;
      s.selected = false;
    }
  }
  list.sort((a, b) => b.score.compareTo(a.score));
  // Önce gözü açık ve net olanlar, yetmezse sıradakiler.
  bool good(Shot s) => !s.closed && s.sharp >= 0.45;
  for (final s in [...list.where(good), ...list.where((s) => !good(s))].take(count)) {
    s.selected = true;
  }
}
