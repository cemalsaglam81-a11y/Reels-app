import 'dart:math';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'shot.dart';
import 'theme.dart';

/// Özne seçimini parmakla düzeltir: boyayarak ekle ya da çıkar.
class MaskEditor extends StatefulWidget {
  const MaskEditor({super.key, required this.shot});
  final Shot shot;
  @override
  State<MaskEditor> createState() => _MaskEditorState();
}

class _MaskEditorState extends State<MaskEditor> {
  ui.Image? img;
  final strokes = <(Offset, double, bool)>[]; // görüntü koordinatında
  bool adding = true;
  double brush = 32;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final next = await widget.shot.load(1440);
    if (mounted) setState(() => img = next);
  }

  void apply() {
    final image = img!;
    final w = image.width, h = image.height;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final rect = Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble());
    canvas.drawRect(rect, Paint()..color = Colors.black);
    final old = widget.shot.mask;
    if (old != null) {
      paintImage(canvas: canvas, rect: rect, image: old, fit: BoxFit.fill);
    }
    for (final (p, r, add) in strokes) {
      canvas.drawCircle(p, r, Paint()..color = add ? Colors.white : Colors.black);
    }
    final picture = recorder.endRecording();
    widget.shot.mask = picture.toImageSync(w, h);
    picture.dispose();
    old?.dispose();
    widget.shot.manualMask = true;
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final image = img;
    return Scaffold(
      appBar: AppBar(title: const Text('Seçimi düzelt'), actions: [
        IconButton(
            tooltip: 'Geri al',
            icon: const Icon(Icons.undo),
            onPressed: strokes.isEmpty ? null : () => setState(strokes.removeLast)),
        IconButton(
            tooltip: 'Tamam',
            icon: const Icon(Icons.check),
            onPressed: image == null ? null : apply),
      ]),
      body: SafeArea(
        child: Column(children: [
          const Padding(
              padding: EdgeInsets.all(8),
              child: Text('Kırmızı alan öznedir', style: TextStyle(color: kMute))),
          Expanded(
            child: image == null
                ? const Center(child: CircularProgressIndicator())
                : LayoutBuilder(builder: (_, box) {
                    final k = min(box.maxWidth / image.width, box.maxHeight / image.height);
                    void add(Offset p) =>
                        setState(() => strokes.add((p / k, brush / 2 / k, adding)));
                    return Center(
                      child: GestureDetector(
                        onPanDown: (d) => add(d.localPosition),
                        onPanUpdate: (d) => add(d.localPosition),
                        child: CustomPaint(
                            size: Size(image.width * k, image.height * k),
                            painter: _Paint(image, widget.shot.mask, strokes, k)),
                      ),
                    );
                  }),
          ),
          SegmentedButton<bool>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: true, label: Text('Ekle')),
                ButtonSegment(value: false, label: Text('Çıkar')),
              ],
              selected: {adding},
              onSelectionChanged: (v) => setState(() => adding = v.first)),
          Slider(min: 8, max: 100, value: brush, onChanged: (v) => setState(() => brush = v)),
        ]),
      ),
    );
  }
}

class _Paint extends CustomPainter {
  _Paint(this.img, this.mask, this.strokes, this.k);
  final ui.Image img;
  final ui.Image? mask;
  final List<(Offset, double, bool)> strokes;
  final double k;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.clipRect(rect);
    paintImage(canvas: canvas, rect: rect, image: img, fit: BoxFit.fill);
    canvas.saveLayer(rect, Paint()..color = const Color(0x80FFFFFF));
    canvas.saveLayer(rect, Paint());
    if (mask != null) {
      // Gri maskenin parlaklığını saydamlığa çevirip kırmızı boya.
      canvas.drawImageRect(
          mask!,
          Rect.fromLTWH(0, 0, mask!.width.toDouble(), mask!.height.toDouble()),
          rect,
          Paint()
            ..colorFilter = const ColorFilter.matrix(
                [0, 0, 0, 0, 255, 0, 0, 0, 0, 31, 0, 0, 0, 0, 31, 1, 0, 0, 0, 0]));
    }
    for (final (p, r, add) in strokes) {
      canvas.drawCircle(
          p * k,
          r * k,
          Paint()
            ..color = kRed
            ..blendMode = add ? BlendMode.srcOver : BlendMode.clear);
    }
    canvas.restore();
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Paint old) => true;
}
