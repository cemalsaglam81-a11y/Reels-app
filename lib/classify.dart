import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'package:google_mlkit_image_labeling/google_mlkit_image_labeling.dart';
import 'package:google_mlkit_subject_segmentation/google_mlkit_subject_segmentation.dart';
import 'package:tflite_flutter/tflite_flutter.dart';
import 'cluster.dart';
import 'shot.dart';

/// Bir fotoğraftaki tek bir yüz, hayvan ya da nesne.
class Item {
  Item(this.shot, this.photo, this.kind, this.vec, this.crop);
  final Shot shot;
  final int photo;
  final Kind kind;
  final Float32List vec; // benzerlik imzası
  final Uint8List crop; // önizleme (PNG)
}

/// Görüntünün [r] bölgesini [angle] derece düzelterek size x size keser.
Future<ui.Image> _cut(ui.Image img, ui.Rect r, int size, [double angle = 0]) async {
  final recorder = ui.PictureRecorder();
  final side = max(r.width, r.height);
  ui.Canvas(recorder)
    ..translate(size / 2, size / 2)
    ..scale(size / side)
    ..rotate(angle * pi / 180)
    ..translate(-r.center.dx, -r.center.dy)
    ..drawImage(img, ui.Offset.zero, ui.Paint()..filterQuality = ui.FilterQuality.medium);
  final picture = recorder.endRecording();
  final out = await picture.toImage(size, size);
  picture.dispose();
  return out;
}

/// Klasör önizlemesi küçük tutulur; binlerce kare belleği doldurmasın.
Future<Uint8List> _thumb(ui.Image img) async {
  final small = await _cut(img, ui.Rect.fromLTWH(0, 0, img.width * 1.0, img.height * 1.0), 128);
  final out = await _png(small);
  small.dispose();
  return out;
}

Future<Uint8List> _png(ui.Image img) async =>
    (await img.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();

class Classifier {
  Classifier._(this._face, this._look);
  final Interpreter _face, _look;
  final _detector = FaceDetector(
      options: FaceDetectorOptions(
          performanceMode: FaceDetectorMode.accurate, minFaceSize: 0.05));
  final _labeler = ImageLabeler(options: ImageLabelerOptions(confidenceThreshold: 0.4));
  final _segmenter = SubjectSegmenter(
      options: SubjectSegmenterOptions(
          enableForegroundBitmap: false,
          enableForegroundConfidenceMask: false,
          enableMultipleSubjects: SubjectResultOptions(
              enableConfidenceMask: true, enableSubjectBitmap: false)));
  final _temp = File('${Directory.systemTemp.path}/sinif.png');

  /// Özne ayırma modeli henüz inmediyse burada hata mesajı kalır.
  String warning = '';

  static Future<Classifier> create() async {
    final options = InterpreterOptions()..threads = 4;
    return Classifier._(
        await Interpreter.fromAsset('assets/models/facenet.tflite', options: options),
        await Interpreter.fromAsset('assets/models/embedder.tflite', options: options));
  }

  Future<Float32List> _embed(Interpreter model, ui.Image img, bool whiten) async {
    final n = img.width;
    final px = (await img.toByteData(format: ui.ImageByteFormat.rawRgba))!.buffer.asUint8List();
    final input = Float32List(n * n * 3);
    for (var i = 0, j = 0; i < px.length; i += 4) {
      input[j++] = px[i].toDouble();
      input[j++] = px[i + 1].toDouble();
      input[j++] = px[i + 2].toDouble();
    }
    var mean = 0.0, std = 255.0;
    if (whiten) {
      // FaceNet: her yüz kendi ortalama ve sapmasına göre ölçeklenir.
      mean = input.fold(0.0, (s, x) => s + x) / input.length;
      std = max(1.0, sqrt(input.fold(0.0, (s, x) => s + (x - mean) * (x - mean)) / input.length));
    }
    for (var i = 0; i < input.length; i++) {
      input[i] = (input[i] - mean) / std;
    }
    final size = model.getOutputTensor(0).shape.last;
    final output = List.filled(size, 0.0).reshape([1, size]);
    model.run(input.reshape([1, n, n, 3]), output);
    return normalize((output[0] as List).cast<double>());
  }

  Future<List<Item>> scan(Shot shot, int photo) async {
    final img = await shot.load(1600);
    await _temp.writeAsBytes(await _png(img), flush: true);
    final input = InputImage.fromFilePath(_temp.path);
    final items = <Item>[];

    final faces = await _detector.processImage(input);
    for (final f in faces) {
      final box = f.boundingBox;
      if (max(box.width, box.height) < 40) continue;
      final crop = await _cut(img, box, 160, f.headEulerAngleZ ?? 0);
      items.add(Item(shot, photo, Kind.face, await _embed(_face, crop, true), await _thumb(crop)));
      crop.dispose();
    }

    if (items.isEmpty) {
      var boxes = <ui.Rect>[];
      try {
        final result = await _segmenter.processImage(input);
        boxes = [
          for (final s in result.subjects)
            if (s.width * s.height > img.width * img.height * 0.005)
              ui.Rect.fromLTWH(s.startX.toDouble(), s.startY.toDouble(),
                  s.width.toDouble(), s.height.toDouble())
        ];
      } catch (e) {
        warning = 'Özne ayırma modeli henüz hazır değil, fotoğrafın tamamı kullanıldı.';
      }
      if (boxes.isEmpty) {
        boxes = [ui.Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble())];
      }
      for (final box in boxes) {
        final crop = await _cut(img, box, 224);
        await _temp.writeAsBytes(await _png(crop), flush: true);
        final labels = await _labeler.processImage(InputImage.fromFilePath(_temp.path));
        final kind = labels.any((l) => animalLabels.contains(l.label)) ? Kind.animal : Kind.object;
        items.add(Item(shot, photo, kind, await _embed(_look, crop, false), await _thumb(crop)));
        crop.dispose();
      }
    }
    img.dispose();
    return items;
  }

  Future<void> close() async {
    await _detector.close();
    await _labeler.close();
    await _segmenter.close();
    _face.close();
    _look.close();
  }
}
