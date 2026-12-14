import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'eraser.dart';
import 'looks.dart';
import 'maskeditor.dart';
import 'render.dart';
import 'shot.dart';
import 'theme.dart';
import 'viewer.dart';

const _tabs = {
  'Işık': [
    ('exposure', 'Pozlama'), ('contrast', 'Kontrast'), ('highlights', 'Parlak alan'),
    ('shadows', 'Gölgeler'), ('whites', 'Beyazlar'), ('blacks', 'Siyahlar'),
  ],
  'Renk': [('temp', 'Sıcaklık'), ('tint', 'Renk tonu'), ('vibrance', 'Canlılık'), ('sat', 'Doygunluk')],
  'Detay': [('sharp', 'Keskinlik'), ('clarity', 'Netlik'), ('detail', 'Doku'), ('dehaze', 'Sis giderme')],
  'Efekt': [('vignette', 'Vinyet'), ('grain', 'Gren'), ('fade', 'Soluk film')],
};
const _positive = {'sharp', 'blur', 'vignette', 'grain', 'fade'};

class Editor extends StatefulWidget {
  const Editor({super.key, required this.shots, this.start = 0});
  final int start;
  final List<Shot> shots;
  @override
  State<Editor> createState() => _EditorState();
}

class _EditorState extends State<Editor> {
  late int index = widget.start;
  late final strip = ScrollController(initialScrollOffset: widget.start * 58.0);
  Source? source;
  ui.Image? preview;
  bool before = false;
  bool busy = false;

  Shot get shot => widget.shots[index];

  @override
  void initState() {
    super.initState();
    open(widget.start);
  }

  @override
  void dispose() {
    source?.dispose();
    preview?.dispose();
    strip.dispose();
    super.dispose();
  }

  void say(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> open(int i) async {
    setState(() {
      index = i;
      busy = true;
    });
    try {
      final next = await widget.shots[i].source(2048);
      if (!mounted) return;
      source?.dispose();
      source = next;
      draw();
    } catch (e) {
      say('Açılamadı: $e');
    }
    if (mounted) setState(() => busy = false);
  }

  void draw() {
    final s = source;
    if (s == null) return;
    final old = preview;
    setState(() => preview = s.render(shot.edit));
    WidgetsBinding.instance.addPostFrameCallback((_) => old?.dispose());
  }

  void set(String key, double value) {
    shot.edit.v[key] = value;
    draw();
  }

  Future<void> ensureBlur() async {
    if (!shot.edit.needsMask || source == null || source!.mask != null) return;
    setState(() => busy = true);
    try {
      if (!await shot.findMask(source!)) {
        say('Özne bulunamadı. "Elle düzelt" ile boyayarak seçebilirsin.');
      }
    } catch (e) {
      say('Arka plan ayrılamadı: $e');
    }
    setState(() => busy = false);
    draw();
  }

  Future<void> fixMask() async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => MaskEditor(shot: shot)));
    open(index);
  }

  Widget background() => ListView(padding: const EdgeInsets.only(top: 10), children: [
        Wrap(spacing: 8, runSpacing: 4, children: [
          for (var i = 0; i < cutColors.length; i++)
            ChoiceChip(
                label: Text(cutColors[i].$1),
                selected: shot.edit.cut == i,
                selectedColor: kRed,
                onSelected: busy
                    ? null
                    : (_) {
                        shot.edit.cut = i;
                        draw();
                        ensureBlur();
                      }),
        ]),
        slider(('blur', 'Blur')),
        OutlinedButton.icon(
            onPressed: busy ? null : fixMask,
            icon: const Icon(Icons.brush_outlined),
            label: const Text('Seçimi elle düzelt')),
      ]);

  Future<void> erase() async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => Eraser(shot: shot)));
    shot.forgetMask();
    open(index);
  }

  Future<void> save() async {
    setState(() => busy = true);
    try {
      await shot.save();
      say('Galeriye kaydedildi');
    } catch (e) {
      say('Kaydedilemedi: $e');
    }
    if (mounted) setState(() => busy = false);
  }

  Widget slider((String, String) item) {
    final (key, name) = item;
    final value = shot.edit.v[key]!;
    return Row(children: [
      SizedBox(
          width: 104,
          child: GestureDetector(
              onDoubleTap: () => set(key, key == 'lutAmount' ? 100 : 0),
              child: Text(name, style: const TextStyle(color: kMute, fontSize: 13)))),
      Expanded(
        child: Slider(
            min: _positive.contains(key) || key == 'lutAmount' ? 0 : -100,
            max: 100,
            value: value,
            onChanged: (v) => set(key, v.roundToDouble()),
            onChangeEnd: key == 'blur' ? (_) => ensureBlur() : null),
      ),
      SizedBox(width: 34, child: Text('${value.round()}', textAlign: TextAlign.right)),
    ]);
  }

  Widget looksGrid() => Column(children: [
        Expanded(
          child: GridView.builder(
            padding: const EdgeInsets.symmetric(vertical: 6),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 4, childAspectRatio: 2.3, mainAxisSpacing: 6, crossAxisSpacing: 6),
            itemCount: looks.length,
            itemBuilder: (_, i) {
              final on = shot.edit.lut == i;
              return InkWell(
                onTap: () {
                  shot.edit.lut = i;
                  draw();
                },
                child: Container(
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                      color: on ? kRed : kCard, borderRadius: BorderRadius.circular(10)),
                  child: Text(looks[i].name,
                      textAlign: TextAlign.center, style: const TextStyle(fontSize: 12)),
                ),
              );
            },
          ),
        ),
        slider(('lutAmount', 'LUT gücü')),
      ]);

  @override
  Widget build(BuildContext context) {
    final many = widget.shots.length > 1;
    return DefaultTabController(
      length: _tabs.length + 2,
      child: Scaffold(
        appBar: AppBar(title: const Text('Düzenle'), actions: [
          IconButton(
              tooltip: 'Nesne sil',
              icon: const Icon(Icons.auto_fix_high),
              onPressed: busy ? null : erase),
          IconButton(
              tooltip: 'Sıfırla',
              icon: const Icon(Icons.restart_alt),
              onPressed: () {
                shot.edit.copyFrom(Edit());
                shot.erased = null;
                shot.forgetMask();
                open(index);
              }),
          if (many)
            IconButton(
                tooltip: 'Tümüne uygula',
                icon: const Icon(Icons.library_add_check_outlined),
                onPressed: () {
                  for (final s in widget.shots) {
                    s.edit.copyFrom(shot.edit);
                  }
                  say('Ayarlar ${widget.shots.length} fotoğrafa uygulandı');
                }),
          IconButton(
              tooltip: 'Bu fotoğrafı kaydet',
              icon: const Icon(Icons.download),
              onPressed: busy ? null : save),
        ]),
        body: SafeArea(
          child: Column(children: [
            if (busy) const LinearProgressIndicator(minHeight: 3),
            Expanded(
              child: GestureDetector(
                onLongPressStart: (_) => setState(() => before = true),
                onLongPressEnd: (_) => setState(() => before = false),
                child: SizedBox.expand(
                  child: preview == null
                      ? const Center(child: CircularProgressIndicator())
                      // İki parmakla büyüt / küçült; basılı tut: öncesi.
                      : ZoomView(
                          key: ValueKey(index),
                          onZoom: (_) {},
                          child: RawImage(
                              image: before ? source!.img : preview, fit: BoxFit.contain)),
                ),
              ),
            ),
            if (many)
              SizedBox(
                height: 58,
                child: ListView.builder(
                  controller: strip,
                  scrollDirection: Axis.horizontal,
                  itemCount: widget.shots.length,
                  itemBuilder: (_, i) => GestureDetector(
                    onTap: busy ? null : () => open(i),
                    child: Container(
                      width: 52,
                      margin: const EdgeInsets.all(3),
                      decoration: BoxDecoration(
                          border: Border.all(
                              color: i == index ? kRed : Colors.transparent, width: 2)),
                      child: RotatedBox(
                          quarterTurns: widget.shots[i].turns,
                          child: Image.file(File(widget.shots[i].path),
                              fit: BoxFit.cover, cacheWidth: 150)),
                    ),
                  ),
                ),
              ),
            TabBar(isScrollable: false, labelPadding: EdgeInsets.zero, tabs: [
              const Tab(text: 'LUT'),
              const Tab(text: 'Arka plan'),
              for (final t in _tabs.keys) Tab(text: t),
            ]),
            SizedBox(
              height: 250,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: TabBarView(physics: const NeverScrollableScrollPhysics(), children: [
                  looksGrid(),
                  background(),
                  for (final list in _tabs.values)
                    ListView(children: [for (final item in list) slider(item)]),
                ]),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}
