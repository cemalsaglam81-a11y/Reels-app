import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:google_mlkit_selfie_segmentation/google_mlkit_selfie_segmentation.dart';
import 'looks.dart';

/// Ayar adları, shader'daki sırayla.
const paramKeys = [
  'exposure', 'contrast', 'highlights', 'shadows', 'whites', 'blacks',
  'temp', 'tint', 'vibrance', 'sat',
  'sharp', 'clarity', 'detail', 'dehaze', 'vignette', 'grain', 'fade',
  'lutAmount', 'blur',
];

class Edit {
  Edit();
  final Map<String, double> v = {for (final k in paramKeys) k: k == 'lutAmount' ? 100 : 0};
  int lut = 0;

  void copyFrom(Edit o) {
    v.addAll(o.v);
    lut = o.lut;
  }

  bool get changed => lut != 0 || v.entries.any((e) => e.key != 'lutAmount' && e.value != 0);
}

/// Fotoğrafı açar; uzun kenarı [maxSide] ile sınırlar ve döndürür.
Future<ui.Image> loadImage(String path, int turns, int maxSide) async {
  final buffer = await ui.ImmutableBuffer.fromUint8List(await File(path).readAsBytes());
  final codec = await ui.instantiateImageCodecWithSize(buffer, getTargetSize: (w, h) {
    if (max(w, h) <= maxSide) return ui.TargetImageSize(width: w, height: h);
    return w >= h
        ? ui.TargetImageSize(width: maxSide)
        : ui.TargetImageSize(height: maxSide);
  });
  final img = (await codec.getNextFrame()).image;
  codec.dispose();
  if (turns % 4 == 0) return img;
  final w = turns.isOdd ? img.height : img.width;
  final h = turns.isOdd ? img.width : img.height;
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder)
    ..translate(w / 2, h / 2)
    ..rotate(turns * pi / 2)
    ..drawImage(img, ui.Offset(-img.width / 2, -img.height / 2), ui.Paint());
  final picture = recorder.endRecording();
  final out = await picture.toImage(w, h);
  picture.dispose();
  img.dispose();
  return out;
}

ui.Image _scaled(ui.Image src, int w, int h, double sigma) {
  final recorder = ui.PictureRecorder();
  final paint = ui.Paint()..filterQuality = ui.FilterQuality.medium;
  if (sigma > 0) {
    paint.imageFilter = ui.ImageFilter.blur(
        sigmaX: sigma, sigmaY: sigma, tileMode: ui.TileMode.clamp);
  }
  ui.Canvas(recorder).drawImageRect(
      src,
      ui.Rect.fromLTWH(0, 0, src.width.toDouble(), src.height.toDouble()),
      ui.Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
      paint);
  final picture = recorder.endRecording();
  final out = picture.toImageSync(w, h);
  picture.dispose();
  return out;
}

Future<ui.Image> imageFromRgba(Uint8List rgba, int w, int h) {
  final done = Completer<ui.Image>();
  ui.decodeImageFromPixels(rgba, w, h, ui.PixelFormat.rgba8888, done.complete);
  return done.future;
}

Future<ui.Image> _lutAtlas(Look look) {
  const n = 17;
  final data = Uint8List(n * n * n * 4);
  for (var b = 0; b < n; b++) {
    for (var g = 0; g < n; g++) {
      for (var r = 0; r < n; r++) {
        final c = look.fn([r / 16, g / 16, b / 16]);
        final i = (g * n * n + b * n + r) * 4;
        for (var k = 0; k < 3; k++) {
          data[i + k] = (c[k].clamp(0, 1) * 255).round();
        }
        data[i + 3] = 255;
      }
    }
  }
  return imageFromRgba(data, n * n, n);
}

final _atlases = <int, ui.Image>{};
ui.FragmentProgram? _program;

/// Bir fotoğrafın GPU'da işlenmeye hazır hali.
class Source {
  Source._(this.img, this.wide, this.bg);
  final ui.Image img, wide, bg;
  ui.Image? mask;

  static Future<Source> from(ui.Image img) async {
    _program ??= await ui.FragmentProgram.fromAsset('shaders/edit.frag');
    for (var i = 0; i < looks.length; i++) {
      _atlases[i] ??= await _lutAtlas(looks[i]);
    }
    final long = max(img.width, img.height);
    ui.Image small(int side, double sigma) => _scaled(
        img,
        max(1, img.width * side ~/ long),
        max(1, img.height * side ~/ long),
        sigma);
    return Source._(img, small(180, 2), small(480, 5));
  }

  /// Kişiyi arka plandan ayırır. Kişi bulunamazsa false döner.
  Future<bool> findPerson() async {
    if (mask != null) return true;
    final small = _scaled(img, max(1, img.width ~/ 2), max(1, img.height ~/ 2), 0);
    final png = await small.toByteData(format: ui.ImageByteFormat.png);
    small.dispose();
    final temp = File('${Directory.systemTemp.path}/maske.png');
    await temp.writeAsBytes(png!.buffer.asUint8List(), flush: true);
    final segmenter = SelfieSegmenter(mode: SegmenterMode.single);
    final m = await segmenter.processImage(InputImage.fromFilePath(temp.path));
    await segmenter.close();
    if (m == null) return false;
    final data = Uint8List(m.width * m.height * 4);
    var sum = 0.0;
    for (var i = 0; i < m.width * m.height; i++) {
      final c = m.confidences[i];
      sum += c;
      data[i * 4] = data[i * 4 + 1] = data[i * 4 + 2] = (c * 255).round();
      data[i * 4 + 3] = 255;
    }
    if (sum / (m.width * m.height) < 0.01) return false;
    mask = await imageFromRgba(data, m.width, m.height);
    return true;
  }

  ui.Image render(Edit e, {int? width, int? height}) {
    final w = width ?? img.width, h = height ?? img.height;
    final shader = _program!.fragmentShader();
    final step = max(1.0, max(img.width, img.height) / 1440);
    var i = 0;
    for (final x in [w.toDouble(), h.toDouble(), step / img.width, step / img.height]) {
      shader.setFloat(i++, x);
    }
    for (final k in paramKeys) {
      shader.setFloat(i++, k == 'blur' && mask == null ? 0 : e.v[k]!);
    }
    shader
      ..setImageSampler(0, img)
      ..setImageSampler(1, wide)
      ..setImageSampler(2, bg)
      ..setImageSampler(3, mask ?? wide)
      ..setImageSampler(4, _atlases[e.lut]!);
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder).drawRect(
        ui.Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
        ui.Paint()..shader = shader);
    final picture = recorder.endRecording();
    final out = picture.toImageSync(w, h);
    picture.dispose();
    shader.dispose();
    return out;
  }

  void dispose() {
    img.dispose();
    wide.dispose();
    bg.dispose();
    mask?.dispose();
  }
}
