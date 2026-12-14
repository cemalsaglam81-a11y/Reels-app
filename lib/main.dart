import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'engine.dart' as engine;

const native = MethodChannel('cemoxsound/native');
const red = Color(0xFFE10613);

void main() => runApp(MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'CemoXsound',
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        colorSchemeSeed: red,
        scaffoldBackgroundColor: const Color(0xFF0B0B0D),
      ),
      home: const Home(),
    ));

class Home extends StatefulWidget {
  const Home({super.key});
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  String? path, name, before, after, saved;
  bool busy = false, repair = true, isVideo = true;
  double strength = 0; // model sınırı (dB), 0 = en güçlü
  double progress = 0;
  String status = '';
  String? playing;

  Future<void> pick(FileType type) async {
    final r = await FilePicker.platform.pickFiles(type: type);
    final f = r?.files.single;
    if (f?.path == null) return;
    await native.invokeMethod('stop');
    setState(() {
      path = f!.path;
      name = f.name;
      isVideo = type == FileType.video;
      before = after = saved = playing = null;
      status = '';
    });
  }

  Future<String> model(Directory dir) async {
    final file = File('${dir.path}/dpdfnet48.onnx');
    final data = await rootBundle.load('assets/models/dpdfnet2_48khz_hr.onnx');
    if (!await file.exists() || await file.length() != data.lengthInBytes) {
      await file.writeAsBytes(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes), flush: true);
    }
    return file.path;
  }

  Future<void> run() async {
    await native.invokeMethod('stop');
    setState(() {
      busy = true;
      progress = 0;
      status = 'Ses videodan ayrılıyor';
      after = saved = playing = null;
    });
    try {
      final dir = Directory((await native.invokeMethod<String>('cacheDir'))!);
      final raw = '${dir.path}/raw.f32', clean = '${dir.path}/clean.f32';
      final rate = (await native.invokeMethod<int>('decode', {'input': path, 'output': raw}))!;
      await engine.process(
        engine.Job(raw, clean, await model(dir), rate, strength, repair),
        (p, s) => setState(() {
          progress = p;
          status = s;
        }),
      );
      setState(() {
        progress = 0.9;
        status = 'Dosyalar kaydediliyor';
      });
      final base = name!.replaceAll(RegExp(r'\.[^.]*$'), '');
      final r = await native.invokeMapMethod<String, String>('export', {
        'input': path,
        'pcm': clean,
        'name': 'CemoXsound_${base}_${DateTime.now().millisecondsSinceEpoch ~/ 1000}',
        'video': isVideo,
      });
      File(raw).deleteSync();
      File(clean).deleteSync();
      setState(() {
        before = path;
        after = r!['preview'];
        saved = r['saved'];
        progress = 1;
        status = 'Hazır';
      });
    } catch (e) {
      setState(() => status = 'Hata: ${e is PlatformException ? e.message : e}');
    } finally {
      setState(() => busy = false);
    }
  }

  Future<void> play(String which) async {
    if (playing == which) {
      await native.invokeMethod('stop');
      setState(() => playing = null);
      return;
    }
    await native.invokeMethod('play', {'path': which == 'once' ? before : after});
    setState(() => playing = which);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Center(child: Image.asset('assets/logo.png', height: 110)),
            const SizedBox(height: 8),
            const Text('CemoXsound',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 30, fontWeight: FontWeight.w800, letterSpacing: 1)),
            const Text('YouTube ve Instagram için temiz, net ses',
                textAlign: TextAlign.center, style: TextStyle(color: Colors.white60)),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: busy ? null : () => pick(FileType.video),
              icon: const Icon(Icons.movie),
              label: const Text('Video seç'),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: busy ? null : () => pick(FileType.audio),
              icon: const Icon(Icons.mic),
              label: const Text('Ses dosyası seç'),
            ),
            if (name != null) ...[
              const SizedBox(height: 12),
              Text(name!, textAlign: TextAlign.center),
              const SizedBox(height: 16),
              const Text('Gürültü temizleme'),
              const SizedBox(height: 8),
              SegmentedButton<double>(
                segments: const [
                  ButtonSegment(value: 12, label: Text('Hafif')),
                  ButtonSegment(value: 24, label: Text('Orta')),
                  ButtonSegment(value: 0, label: Text('Güçlü')),
                ],
                selected: {strength},
                onSelectionChanged: busy ? null : (s) => setState(() => strength = s.first),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Yaka mikrofonu onarımı'),
                subtitle: const Text('Patlama, çıtırtı ve boğuk sesi düzeltir'),
                value: repair,
                onChanged: busy ? null : (v) => setState(() => repair = v),
              ),
              FilledButton(
                onPressed: busy ? null : run,
                style: FilledButton.styleFrom(
                    backgroundColor: red, foregroundColor: Colors.white, minimumSize: const Size.fromHeight(54)),
                child: const Text('SESİ TEMİZLE', style: TextStyle(fontWeight: FontWeight.bold)),
              ),
            ],
            if (status.isNotEmpty) ...[
              const SizedBox(height: 16),
              if (busy) LinearProgressIndicator(value: progress),
              const SizedBox(height: 8),
              Text(status, textAlign: TextAlign.center),
            ],
            if (after != null) ...[
              const SizedBox(height: 16),
              Row(children: [
                for (final k in ['once', 'sonra'])
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: OutlinedButton.icon(
                        onPressed: () => play(k),
                        icon: Icon(playing == k ? Icons.stop : Icons.play_arrow),
                        label: Text(k == 'once' ? 'Önce' : 'Sonra'),
                      ),
                    ),
                  ),
              ]),
              const SizedBox(height: 12),
              Text(saved ?? '', textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70)),
            ],
          ],
        ),
      ),
    );
  }
}
