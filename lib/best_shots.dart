import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:gal/gal.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'theme.dart';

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
  int turns = 0; // saat yönünde çeyrek dönüş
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

  /// Fotoğrafı verilen genişlikte açar ve çeyrek dönüşleri uygular.
  Future<ui.Image> load(String path, int turns, {int? width}) async {
    final codec = await ui.instantiateImageCodec(
        await File(path).readAsBytes(),
        targetWidth: width);
    final img = (await codec.getNextFrame()).image;
    codec.dispose();
    if (turns % 4 == 0) return img;
    final side = turns.isOdd;
    final w = side ? img.height : img.width;
    final h = side ? img.width : img.height;
    final recorder = ui.PictureRecorder();
    Canvas(recorder)
      ..translate(w / 2, h / 2)
      ..rotate(turns * pi / 2)
      ..drawImage(img, Offset(-img.width / 2, -img.height / 2), Paint());
    final picture = recorder.endRecording();
    final out = await picture.toImage(w, h);
    picture.dispose();
    img.dispose();
    return out;
  }

  Future<void> analyze(Shot s, FaceDetector detector, File temp) async {
    var faces = <Face>[];
    var w = 0, h = 0;
    late List<int> px;
    // İlk geçişte yüz yan yatıksa fotoğrafı çevirip bir daha incele.
    for (var pass = 0; pass < 2; pass++) {
      // Küçük bir kopya üzerinde çalış: hızlı olur, koordinatlar da tutar.
      final img = await load(s.path, s.turns, width: 1280);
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
        final img = await load(s.path, s.turns);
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

  Widget tile(Shot s) {
    return GestureDetector(
      onTap: busy ? null : () => setState(() => s.selected = !s.selected),
      child: Container(
        clipBehavior: Clip.antiAlias,
        decoration:
            BoxDecoration(color: kCard, borderRadius: BorderRadius.circular(16)),
        foregroundDecoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
                color: s.selected ? kRed : Colors.transparent, width: 2.5)),
        child: Stack(fit: StackFit.expand, children: [
          ColorFiltered(
            colorFilter: ColorFilter.matrix(widget.luts[lut]),
            child: RotatedBox(
              quarterTurns: s.turns,
              child: Image.file(File(s.path),
                  fit: BoxFit.cover, cacheWidth: 500),
            ),
          ),
          Positioned(
            top: 4,
            left: 4,
            child: IconButton.filled(
              style: IconButton.styleFrom(backgroundColor: Colors.black54),
              tooltip: 'Döndür',
              icon: const Icon(Icons.rotate_right,
                  color: Colors.white, size: 20),
              onPressed: busy
                  ? null
                  : () => setState(() => s.turns = (s.turns + 1) % 4),
            ),
          ),
          if (s.selected)
            const Positioned(
                top: 12,
                right: 12,
                child: CircleAvatar(
                    radius: 13,
                    backgroundColor: kRed,
                    child: Icon(Icons.check, color: Colors.white, size: 18))),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Container(
              padding: const EdgeInsets.fromLTRB(10, 18, 10, 8),
              decoration: const BoxDecoration(
                  gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Colors.transparent, Colors.black87])),
              child: Text(label(s),
                  style: const TextStyle(color: kSilver, fontSize: 12)),
            ),
          ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final count = shots.where((s) => s.selected).length;
    return Scaffold(
      appBar: AppBar(title: const Text('En iyi kareler')),
      body: SafeArea(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: Text(status,
                maxLines: 8,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: const TextStyle(color: kMute)),
          ),
          if (busy) const LinearProgressIndicator(minHeight: 3),
          SizedBox(
            height: 48,
            child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                children: [
                  for (var i = 0; i < widget.names.length; i++)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: ChoiceChip(
                        label: Text(widget.names[i]),
                        selected: lut == i,
                        showCheckmark: false,
                        selectedColor: kRed,
                        onSelected:
                            busy ? null : (_) => setState(() => lut = i),
                      ),
                    ),
                ]),
          ),
          Expanded(
            child: shots.isEmpty
                ? Center(
                    child: Opacity(
                      opacity: 0.8,
                      child: ClipRRect(
                          borderRadius: BorderRadius.circular(32),
                          child: Image.asset('assets/logo.png', width: 170)),
                    ),
                  )
                : GridView.builder(
                    padding: const EdgeInsets.all(12),
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 2,
                            childAspectRatio: 0.8,
                            mainAxisSpacing: 10,
                            crossAxisSpacing: 10),
                    itemCount: shots.length,
                    itemBuilder: (_, i) => tile(shots[i]),
                  ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
            child: Row(children: [
              Expanded(
                  child: OutlinedButton.icon(
                      onPressed: busy ? null : pick,
                      icon: const Icon(Icons.add_photo_alternate_outlined),
                      label: const Text('Fotoğraf seç'))),
              const SizedBox(width: 10),
              Expanded(
                  child: FilledButton.icon(
                      onPressed: busy || count == 0 ? null : save,
                      icon: const Icon(Icons.download),
                      label: Text('Kaydet ($count)'))),
            ]),
          ),
        ]),
      ),
    );
  }
}
