import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'editor.dart';
import 'folders.dart';
import 'shot.dart';
import 'theme.dart';
import 'viewer.dart';

void main() => runApp(MaterialApp(
    title: 'CemoXframe',
    theme: appTheme,
    debugShowCheckedModeBanner: false,
    home: const Home()));

class Home extends StatefulWidget {
  const Home({super.key});
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  List<Shot> shots = [];
  bool busy = false;
  bool onlyBest = true;
  String status = '';

  List<Shot> get best => shots.where((s) => s.selected).toList();

  Future<void> pick() async {
    final r = await FilePicker.platform.pickFiles(type: FileType.image, allowMultiple: true);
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
    final done = <Shot>[];
    var error = '';
    for (var i = 0; i < list.length; i++) {
      if (!mounted) break;
      setState(() => status = 'İnceleniyor ${i + 1} / ${list.length}');
      try {
        await analyze(list[i], detector);
        done.add(list[i]);
      } catch (e) {
        if (error.isEmpty) error = '$e';
      }
    }
    await detector.close();
    if (!mounted) return;
    rank(done);
    setState(() {
      shots = done;
      busy = false;
      onlyBest = true;
      final failed = list.length - done.length;
      status = '${done.length} fotoğraftan en iyi ${best.length} kare'
          '${failed > 0 ? ' • $failed açılamadı\n$error' : ''}';
    });
  }

  Future<void> saveAll() async {
    final chosen = best;
    setState(() => busy = true);
    var ok = 0;
    try {
      for (final s in chosen) {
        setState(() => status = 'Kaydediliyor ${ok + 1} / ${chosen.length}');
        await s.save();
        ok++;
      }
      status = '$ok fotoğraf galeriye kaydedildi';
    } catch (e) {
      status = 'Kaydedilemedi ($ok kaydedildi): $e';
    }
    if (mounted) setState(() => busy = false);
  }

  Future<void> openEditor() async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => Editor(shots: best)));
    setState(() => busy = true);
    for (final s in shots) {
      try {
        await s.refreshThumb();
      } catch (_) {}
    }
    if (mounted) setState(() => busy = false);
  }

  Widget tile(List<Shot> list, int i) {
    final s = list[i];
    return GestureDetector(
      onTap: busy
          ? null
          : () async {
              await Navigator.push(context,
                  MaterialPageRoute(builder: (_) => Viewer(shots: list, start: i)));
              setState(() {});
            },
      child: Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(color: kCard, borderRadius: BorderRadius.circular(16)),
        foregroundDecoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: s.selected ? kRed : Colors.transparent, width: 2.5)),
        child: Stack(fit: StackFit.expand, children: [
          if (s.thumb != null)
            RawImage(image: s.thumb, fit: BoxFit.cover)
          else
            RotatedBox(
                quarterTurns: s.turns,
                child: Image.file(File(s.path), fit: BoxFit.cover, cacheWidth: 500)),
          Positioned(
            left: 8,
            top: 8,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(color: Colors.black87, borderRadius: BorderRadius.circular(8)),
              child: Text('${(s.score * 100).round()}',
                  style: const TextStyle(fontWeight: FontWeight.w800)),
            ),
          ),
          // Köşedeki daireye dokununca seçime girer ya da çıkar.
          Positioned(
              top: 0,
              right: 0,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: busy ? null : () => setState(() => s.selected = !s.selected),
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: CircleAvatar(
                      radius: 14,
                      backgroundColor: s.selected ? kRed : Colors.black54,
                      child: Icon(s.selected ? Icons.check : Icons.circle_outlined,
                          color: Colors.white, size: 18)),
                ),
              )),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final count = best.length;
    final list = onlyBest ? best : shots;
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 16,
        title: Row(children: [
          ClipRRect(
              borderRadius: BorderRadius.circular(9),
              child: Image.asset('assets/logo.png', width: 38, height: 38)),
          const SizedBox(width: 10),
          const Text.rich(TextSpan(
              style: TextStyle(fontWeight: FontWeight.w300, letterSpacing: 1),
              children: [
                TextSpan(text: 'Cemo'),
                TextSpan(text: 'X', style: TextStyle(color: kRed, fontWeight: FontWeight.w900)),
                TextSpan(text: 'frame'),
              ])),
        ]),
      ),
      body: SafeArea(
        child: Column(children: [
          if (status.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: Text(status,
                  maxLines: 6,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: kMute)),
            ),
          if (busy) const LinearProgressIndicator(minHeight: 3),
          if (shots.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: SegmentedButton<bool>(
                showSelectedIcon: false,
                segments: [
                  ButtonSegment(value: true, label: Text('En iyi $count')),
                  ButtonSegment(value: false, label: Text('Tümü ${shots.length}')),
                ],
                selected: {onlyBest},
                onSelectionChanged: (v) => setState(() => onlyBest = v.first),
              ),
            ),
          Expanded(
            child: shots.isEmpty
                ? Center(
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      ClipRRect(
                          borderRadius: BorderRadius.circular(32),
                          child: Image.asset('assets/logo.png', width: 170)),
                      const SizedBox(height: 20),
                      const Text('Fotoğraflarını seç, en iyi 10 kareyi bulayım',
                          style: TextStyle(color: kMute)),
                    ]),
                  )
                : GridView.builder(
                    padding: const EdgeInsets.all(12),
                    gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 2,
                        childAspectRatio: 0.75,
                        mainAxisSpacing: 10,
                        crossAxisSpacing: 10),
                    itemCount: list.length,
                    itemBuilder: (_, i) => tile(list, i),
                  ),
          ),
          if (shots.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
              child: SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                    onPressed: busy
                        ? null
                        : () => Navigator.push(context,
                            MaterialPageRoute(builder: (_) => Folders(shots: shots))),
                    icon: const Icon(Icons.folder_copy_outlined),
                    label: const Text('Yüz, hayvan ve nesne klasörle')),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
            child: Row(children: [
              Expanded(
                  child: shots.isEmpty
                      ? FilledButton.icon(
                          onPressed: busy ? null : pick,
                          icon: const Icon(Icons.add_photo_alternate_outlined),
                          label: const Text('Fotoğraf seç'))
                      : OutlinedButton(
                          onPressed: busy ? null : pick,
                          child: const Icon(Icons.add_photo_alternate_outlined))),
              if (shots.isNotEmpty) ...[
                const SizedBox(width: 8),
                Expanded(
                    flex: 3,
                    child: FilledButton.icon(
                        onPressed: busy || count == 0 ? null : openEditor,
                        icon: const Icon(Icons.tune),
                        label: const Text('Düzenle'))),
                const SizedBox(width: 8),
                Expanded(
                    flex: 3,
                    child: OutlinedButton.icon(
                        onPressed: busy || count == 0 ? null : saveAll,
                        icon: const Icon(Icons.download),
                        label: Text('Kaydet $count'))),
              ],
            ]),
          ),
        ]),
      ),
    );
  }
}
