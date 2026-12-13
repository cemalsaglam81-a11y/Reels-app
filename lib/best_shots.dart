import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:gal/gal.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';

class Shot {
  Shot(this.path);
  final String path;
  int faces = 0;
  double eyes = 1; // 1 = gözler açık
  double smile = 0;
  double detail = 0; // ham netlik değeri
  double sharp = 0; // gruptaki en nete göre 0-1
  double score = 0;
  bool closed = false;
  bool selected = false;
}

class BestShots extends StatefulWidget {
  const BestShots({super.key, required this.names, required this.luts});
  final List<String> names;
  final List<List<double>> luts;
  @override
  State<BestShots> createState() => _BestShotsState();
}

class _BestShotsState extends State<BestShots> {
  List<Shot> shots = [];
  bool busy = false;
  int lut = 0;
  String status = 'Fotoğrafları seç, en iyileri bulayım';

  Future<void> pick() async {
    final r = await FilePicker.platform
        .pickFiles(type: FileType.image, allowMultiple: true);
    if (r == null || !mounted) return;
    final list = [for (final p in r.paths) if (p != null) Shot(p)];
    setState(() {
      busy = true;
      shots = [];
    });

    final detector = FaceDetector(
        options: FaceDetectorOptions(
            enableClassification: true,
            performanceMode: FaceDetectorMode.accurate,
            minFaceSize: 0.08));
    final temp = File('${Directory.systemTemp.path}/analiz.png');
    final done = <Shot>[];
    var failed = 0;
    var error = '';
    for (var i = 0; i < list.length; i++) {
      if (!mounted) break;
      setState(() => status = 'İnceleniyor ${i + 1} / ${list.length}');
      try {
        await analyze(list[i], detector, temp);
        done.add(list[i]);
      } catch (e) {
        failed++;
        if (error.isEmpty) error = '$e';
      }
    }
    await detector.close();
    if (!mounted) return;
    rank(done);
    setState(() {
      shots = done;
      busy = false;
      status = '${done.where((s) => s.selected).length} en iyi kare seçildi'
          '${failed > 0 ? ' • $failed fotoğraf açılamadı\n$error' : ''}';
    });
  }

  Future<void> analyze(Shot s, FaceDetector detector, File temp) async {
    // Küçük bir kopya üzerinde çalış: hızlı olur, koordinatlar da tutar.
    final codec = await ui.instantiateImageCodec(
        await File(s.path).readAsBytes(),
        targetWidth: 1280);
    final img = (await codec.getNextFrame()).image;
    final w = img.width, h = img.height;
    final png = await img.toByteData(format: ui.ImageByteFormat.png);
    final raw = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
    img.dispose();
    codec.dispose();
    await temp.writeAsBytes(png!.buffer.asUint8List(), flush: true);
    final faces = await detector.processImage(InputImage.fromFilePath(temp.path));
    final px = raw!.buffer.asUint8List();

    s.faces = faces.length;
    if (faces.isEmpty) {
      s.detail = laplacian(px, w, h, Rect.fromLTWH(0, 0, w * 1.0, h * 1.0));
      return;
    }
    var eyes = 0.0, smile = 0.0, detail = 0.0;
    for (final f in faces) {
      final open = min(f.leftEyeOpenProbability ?? 1.0,
          f.rightEyeOpenProbability ?? 1.0);
      if (open < 0.4) s.closed = true;
      eyes += open;
      smile += f.smilingProbability ?? 0;
      detail = max(detail, laplacian(px, w, h, f.boundingBox));
    }
    s.eyes = eyes / faces.length;
    s.smile = smile / faces.length;
    s.detail = detail;
  }

  /// Laplacian varyansı: yüksek değer daha net görüntü demek.
  double laplacian(List<int> p, int w, int h, Rect r) {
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
        final v = 4 * gray(x, y) -
            gray(x - 1, y) -
            gray(x + 1, y) -
            gray(x, y - 1) -
            gray(x, y + 1);
        sum += v;
        sq += v * v;
        n++;
      }
    }
    if (n == 0) return 0;
    final mean = sum / n;
    return sq / n - mean * mean;
  }

  void rank(List<Shot> list) {
    // Yüzlü ve yüzsüz kareler kendi içinde karşılaştırılır.
    for (final group in [
      list.where((s) => s.faces > 0),
      list.where((s) => s.faces == 0)
    ]) {
      final top = group.fold(0.0, (m, s) => max(m, s.detail));
      for (final s in group) {
        s.sharp = top == 0 ? 0 : sqrt(s.detail / top);
        s.score = s.faces > 0
            ? 0.45 * s.sharp + 0.4 * s.eyes + 0.15 * s.smile
            : 0.6 * s.sharp;
      }
    }
    list.sort((a, b) => b.score.compareTo(a.score));
    // En iyi dörtte biri (en az 1, gözü kapalı ve bulanık olanlar hariç).
    var left = max(1, (list.length / 4).ceil());
    for (final s in list) {
      if (left == 0) break;
      if (!s.closed && s.sharp >= 0.45) {
        s.selected = true;
        left--;
      }
    }
  }

  Future<void> save() async {
    final chosen = shots.where((s) => s.selected).toList();
    if (chosen.isEmpty) return;
    setState(() => busy = true);
    var ok = 0;
    try {
      if (!await Gal.hasAccess()) await Gal.requestAccess();
      for (final s in chosen) {
        setState(() => status = 'Kaydediliyor ${ok + 1} / ${chosen.length}');
        final codec =
            await ui.instantiateImageCodec(await File(s.path).readAsBytes());
        final img = (await codec.getNextFrame()).image;
        final recorder = ui.PictureRecorder();
        Canvas(recorder).drawImage(img, Offset.zero,
            Paint()..colorFilter = ColorFilter.matrix(widget.luts[lut]));
        final picture = recorder.endRecording();
        final out = await picture.toImage(img.width, img.height);
        final data = await out.toByteData(format: ui.ImageByteFormat.png);
        await Gal.putImageBytes(data!.buffer.asUint8List());
        img.dispose();
        out.dispose();
        picture.dispose();
        codec.dispose();
        ok++;
        if (!mounted) return;
      }
      status = '$ok fotoğraf galeriye kaydedildi';
    } catch (e) {
      status = 'Kaydedilemedi ($ok kaydedildi): $e';
    }
    if (mounted) setState(() => busy = false);
  }

  String label(Shot s) {
    final parts = ['${(s.score * 100).round()} puan'];
    parts.add(s.faces == 0 ? 'yüz yok' : '${s.faces} yüz');
    if (s.closed) parts.add('göz kapalı');
    if (s.sharp < 0.45) parts.add('bulanık');
    return parts.join(' • ');
  }

  @override
  Widget build(BuildContext context) {
    final count = shots.where((s) => s.selected).length;
    return Scaffold(
      appBar: AppBar(title: const Text('En iyi kareler')),
      body: SafeArea(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.all(8),
            child: Text(status, maxLines: 8, overflow: TextOverflow.ellipsis),
          ),
          if (busy) const LinearProgressIndicator(),
          Expanded(
            child: GridView.builder(
              padding: const EdgeInsets.all(8),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2, mainAxisSpacing: 8, crossAxisSpacing: 8),
              itemCount: shots.length,
              itemBuilder: (_, i) {
                final s = shots[i];
                return GestureDetector(
                  onTap: busy
                      ? null
                      : () => setState(() => s.selected = !s.selected),
                  child: Stack(fit: StackFit.expand, children: [
                    ColorFiltered(
                      colorFilter: ColorFilter.matrix(widget.luts[lut]),
                      child: Image.file(File(s.path),
                          fit: BoxFit.cover, cacheWidth: 500),
                    ),
                    if (s.selected)
                      const Positioned(
                          top: 6,
                          right: 6,
                          child: Icon(Icons.check_circle,
                              color: Colors.greenAccent, size: 30)),
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: Container(
                        color: Colors.black54,
                        padding: const EdgeInsets.all(4),
                        child: Text(label(s),
                            style: const TextStyle(
                                color: Colors.white, fontSize: 12)),
                      ),
                    ),
                  ]),
                );
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(8),
            child: Wrap(
                spacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  ElevatedButton(
                      onPressed: busy ? null : pick,
                      child: const Text('Fotoğraf seç')),
                  DropdownButton<int>(
                    value: lut,
                    items: [
                      for (var i = 0; i < widget.names.length; i++)
                        DropdownMenuItem(value: i, child: Text(widget.names[i]))
                    ],
                    onChanged:
                        busy ? null : (v) => setState(() => lut = v ?? 0),
                  ),
                  ElevatedButton(
                      onPressed: busy || count == 0 ? null : save,
                      child: Text('Kaydet ($count)')),
                ]),
          ),
        ]),
      ),
    );
  }
}
