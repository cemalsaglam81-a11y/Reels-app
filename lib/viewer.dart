import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'editor.dart';
import 'shot.dart';
import 'theme.dart';

/// Tam ekran fotoğraf ve puan ayrıntıları.
class Viewer extends StatefulWidget {
  const Viewer({super.key, required this.shots, required this.start});
  final List<Shot> shots;
  final int start;
  @override
  State<Viewer> createState() => _ViewerState();
}

class _ViewerState extends State<Viewer> {
  late final pages = PageController(initialPage: widget.start);
  late int index = widget.start;
  ui.Image? image;
  String? error;
  bool zoomed = false;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final wanted = index;
    setState(() {
      image = null;
      error = null;
    });
    try {
      final img = await widget.shots[wanted].rendered(2048);
      if (mounted && wanted == index) setState(() => image = img);
    } catch (e) {
      if (mounted && wanted == index) setState(() => error = '$e');
    }
  }

  Widget bar(String name, double value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(children: [
          SizedBox(width: 90, child: Text(name, style: const TextStyle(color: kMute))),
          Expanded(child: LinearProgressIndicator(value: value, minHeight: 6)),
          SizedBox(width: 44, child: Text('${(value * 100).round()}', textAlign: TextAlign.right)),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final s = widget.shots[index];
    return Scaffold(
      appBar: AppBar(
        title: Text('${index + 1} / ${widget.shots.length}'),
        actions: [
          IconButton(
              tooltip: 'Döndür',
              icon: const Icon(Icons.rotate_right),
              onPressed: () {
                s.turns = (s.turns + 1) % 4;
                s.erased = null;
                s.thumb = null;
                s.forgetMask();
                load();
              }),
          IconButton(
              tooltip: 'Düzenle',
              icon: const Icon(Icons.tune),
              onPressed: () async {
                await Navigator.push(
                    context, MaterialPageRoute(builder: (_) => Editor(shots: [s])));
                await s.refreshThumb();
                load();
              }),
        ],
      ),
      body: SafeArea(
        child: Column(children: [
          Expanded(
            child: PageView.builder(
              controller: pages,
              physics: zoomed ? const NeverScrollableScrollPhysics() : null,
              itemCount: widget.shots.length,
              onPageChanged: (i) {
                index = i;
                load();
              },
              itemBuilder: (_, i) {
                if (i != index || image == null) {
                  return Center(
                      child: error == null || i != index
                          ? const CircularProgressIndicator()
                          : Text(error!));
                }
                return ZoomView(
                    onZoom: (z) => setState(() => zoomed = z),
                    child: RawImage(image: image, fit: BoxFit.contain));
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: Column(children: [
              Row(children: [
                Text('${(s.score * 100).round()}',
                    style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w800, color: kRed)),
                const SizedBox(width: 8),
                Expanded(
                    child: Text(
                        'puan • ${s.faces == 0 ? 'yüz yok' : '${s.faces} yüz'}'
                        '${s.closed ? ' • göz kapalı' : ''}${s.sharp < 0.45 ? ' • bulanık' : ''}')),
                FilterChip(
                    label: const Text('Seçili'),
                    selected: s.selected,
                    selectedColor: kRed,
                    onSelected: (v) => setState(() => s.selected = v)),
              ]),
              bar('Netlik', s.sharp),
              bar('Işık', s.light),
              if (s.faces > 0) bar('Gözler açık', s.eyes),
              if (s.faces > 0) bar('Gülümseme', s.smile),
            ]),
          ),
        ]),
      ),
    );
  }
}

/// İki parmakla yakınlaştırma; yakınlaşınca sayfa kaydırmayı durdurur.
class ZoomView extends StatefulWidget {
  const ZoomView({super.key, required this.child, required this.onZoom});
  final Widget child;
  final ValueChanged<bool> onZoom;
  @override
  State<ZoomView> createState() => _ZoomViewState();
}

class _ZoomViewState extends State<ZoomView> {
  final transform = TransformationController();
  @override
  void dispose() {
    transform.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => InteractiveViewer(
        transformationController: transform,
        maxScale: 8,
        onInteractionEnd: (_) => widget.onZoom(transform.value.getMaxScaleOnAxis() > 1.05),
        child: SizedBox.expand(child: widget.child),
      );
}
