import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'inpaint.dart';
import 'render.dart';
import 'shot.dart';
import 'theme.dart';

/// Parmakla boyanan yeri siler ve çevresine göre doldurur.
class Eraser extends StatefulWidget {
  const Eraser({super.key, required this.shot});
  final Shot shot;
  @override
  State<Eraser> createState() => _EraserState();
}

class _EraserState extends State<Eraser> {
  ui.Image? img;
  final strokes = <(Offset, double)>[]; // görüntü koordinatında
  final history = <String?>[];
  double brush = 24;
  bool busy = false;
  static int _serial = 0;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final next = await widget.shot.load(3000);
    if (mounted) setState(() => img = next);
  }

  Future<void> run() async {
    final image = img!;
    setState(() => busy = true);
    try {
      final w = image.width, h = image.height;
      final rgba = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!
          .buffer
          .asUint8List();
      final mask = Uint8List(w * h);
      for (final (p, r) in strokes) {
        for (var y = max(0, (p.dy - r).floor()); y < min(h, (p.dy + r).ceil()); y++) {
          for (var x = max(0, (p.dx - r).floor()); x < min(w, (p.dx + r).ceil()); x++) {
            if ((x - p.dx) * (x - p.dx) + (y - p.dy) * (y - p.dy) <= r * r) {
              mask[y * w + x] = 1;
            }
          }
        }
      }
      final out = await compute(inpaint, (rgba: rgba, mask: mask, w: w, h: h));
      final result = await imageFromRgba(out, w, h);
      final png = await result.toByteData(format: ui.ImageByteFormat.png);
      final file = File('${Directory.systemTemp.path}/silinmis_'
          '${DateTime.now().millisecondsSinceEpoch}_${_serial++}.png');
      await file.writeAsBytes(png!.buffer.asUint8List(), flush: true);
      history.add(widget.shot.erased);
      widget.shot.erased = file.path;
      strokes.clear();
      img = result;
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Silinemedi: $e')));
      }
    }
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final image = img;
    return Scaffold(
      appBar: AppBar(title: const Text('Nesne sil'), actions: [
        IconButton(
            tooltip: 'Geri al',
            icon: const Icon(Icons.undo),
            onPressed: busy || (history.isEmpty && strokes.isEmpty)
                ? null
                : () {
                    if (strokes.isNotEmpty) {
                      setState(strokes.clear);
                    } else {
                      widget.shot.erased = history.removeLast();
                      load();
                    }
                  }),
      ]),
      body: SafeArea(
        child: Column(children: [
          if (busy) const LinearProgressIndicator(minHeight: 3),
          const Padding(
              padding: EdgeInsets.all(8),
              child: Text('Silmek istediğin nesnenin üstünü boya',
                  style: TextStyle(color: kMute))),
          Expanded(
            child: image == null
                ? const Center(child: CircularProgressIndicator())
                : LayoutBuilder(builder: (_, box) {
                    final k = min(box.maxWidth / image.width, box.maxHeight / image.height);
                    void add(Offset p) {
                      if (!busy) setState(() => strokes.add((p / k, brush / 2 / k)));
                    }

                    return Center(
                      child: GestureDetector(
                        onPanDown: (d) => add(d.localPosition),
                        onPanUpdate: (d) {
                          // Aradaki boşlukları doldur.
                          final from = d.localPosition - d.delta;
                          final n = max(1, (d.delta.distance / (brush / 4)).ceil());
                          for (var i = 1; i <= n; i++) {
                            add(Offset.lerp(from, d.localPosition, i / n)!);
                          }
                        },
                        child: CustomPaint(
                            size: Size(image.width * k, image.height * k),
                            painter: _Paint(image, strokes, k)),
                      ),
                    );
                  }),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            child: Row(children: [
              const Text('Fırça'),
              Expanded(
                  child: Slider(
                      min: 8, max: 80, value: brush, onChanged: (v) => setState(() => brush = v))),
              FilledButton.icon(
                  onPressed: busy || strokes.isEmpty ? null : run,
                  icon: const Icon(Icons.auto_fix_high),
                  label: const Text('Sil')),
            ]),
          ),
        ]),
      ),
    );
  }
}

class _Paint extends CustomPainter {
  _Paint(this.img, this.strokes, this.k);
  final ui.Image img;
  final List<(Offset, double)> strokes;
  final double k;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    paintImage(canvas: canvas, rect: Offset.zero & size, image: img, fit: BoxFit.fill);
    canvas.saveLayer(Offset.zero & size, Paint()..color = const Color(0x80FFFFFF));
    for (final (p, r) in strokes) {
      canvas.drawCircle(p * k, r * k, Paint()..color = kRed);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Paint old) => true;
}
