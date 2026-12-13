import 'dart:async';
import 'dart:io';
import 'package:audio_waveforms/audio_waveforms.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';
import 'best_shots.dart';

void main() => runApp(const MaterialApp(
    debugShowCheckedModeBanner: false, home: Studio()));

class Studio extends StatefulWidget {
  const Studio({super.key});
  @override
  State<Studio> createState() => _StudioState();
}

class _StudioState extends State<Studio> {
  VideoPlayerController? video;
  VideoPlayerController? music;
  List<int> beats = [];
  int next = 0;
  int lut = 0;
  bool busy = false;
  Timer? timer;
  String status = 'Video ve müzik seç';

  final names = ['Normal', 'Sıcak', 'Teal-Orange', 'Siyah-Beyaz', 'Canlı', 'Soğuk'];
  final List<List<double>> luts = [
    [1, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 1, 0],
    [1.1, 0, 0, 0, 10, 0, 1, 0, 0, 0, 0, 0, 0.85, 0, -10, 0, 0, 0, 1, 0],
    [1.2, 0, 0, 0, 0, 0, 1, 0.1, 0, 0, 0, 0.1, 1.1, 0, 10, 0, 0, 0, 1, 0],
    [0.35, 0.6, 0.1, 0, -15, 0.35, 0.6, 0.1, 0, -15, 0.35, 0.6, 0.1, 0, -15, 0, 0, 0, 1, 0],
    [1.4724, -0.4291, -0.0433, 0, 0, -0.1276, 1.1709, -0.0433, 0, 0, -0.1276, -0.4291, 1.5567, 0, 0, 0, 0, 0, 1, 0],
    [0.9, 0, 0, 0, 0, 0, 1, 0, 0, 5, 0, 0, 1.2, 0, 15, 0, 0, 0, 1, 0],
  ];

  Future<void> pickVideo() async {
    final r = await FilePicker.platform.pickFiles(type: FileType.video);
    if (r == null || r.files.single.path == null) return;
    video?.dispose();
    final c = VideoPlayerController.file(File(r.files.single.path!));
    await c.initialize();
    await c.setVolume(0);
    await c.setLooping(true);
    setState(() => video = c);
  }

  Future<void> pickMusic() async {
    final r = await FilePicker.platform.pickFiles(type: FileType.audio);
    if (r == null || r.files.single.path == null) return;
    final path = r.files.single.path!;
    setState(() {
      busy = true;
      status = 'Müzik analiz ediliyor...';
    });
    music?.dispose();
    final m = VideoPlayerController.file(File(path));
    await m.initialize();
    final ms = m.value.duration.inMilliseconds;
    final n = (ms / 50).round();
    final pc = PlayerController();
    final data = await pc.extractWaveformData(path: path, noOfSamples: n);
    pc.dispose();
    final found = <int>[];
    if (data.length > 2) {
      final avg =
          data.map((e) => e.abs()).reduce((a, b) => a + b) / data.length;
      final per = ms / data.length;
      for (int i = 1; i < data.length - 1; i++) {
        final v = data[i].abs();
        if (v > avg * 1.5 &&
            v >= data[i - 1].abs() &&
            v >= data[i + 1].abs()) {
          final t = (i * per).round();
          if (found.isEmpty || t - found.last > 300) found.add(t);
        }
      }
    }
    setState(() {
      music = m;
      beats = found;
      busy = false;
      status = '${found.length} vuruş (beat) bulundu';
    });
  }

  Future<void> play() async {
    if (video == null || music == null) return;
    timer?.cancel();
    next = 0;
    setState(() => lut = 0);
    await video!.seekTo(Duration.zero);
    await music!.seekTo(Duration.zero);
    await video!.play();
    await music!.play();
    timer = Timer.periodic(const Duration(milliseconds: 30), (_) {
      final pos = music!.value.position.inMilliseconds;
      var changed = false;
      while (next < beats.length && beats[next] <= pos) {
        next++;
        lut = (lut + 1) % luts.length;
        changed = true;
      }
      if (changed) setState(() {});
      if (!music!.value.isPlaying && pos > 0) stop();
    });
  }

  void stop() {
    timer?.cancel();
    video?.pause();
    music?.pause();
  }

  @override
  void dispose() {
    timer?.cancel();
    video?.dispose();
    music?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Reels Studio'), actions: [
        TextButton.icon(
          onPressed: () {
            stop();
            Navigator.push(
                context,
                MaterialPageRoute(
                    builder: (_) => BestShots(names: names, luts: luts)));
          },
          icon: const Icon(Icons.face),
          label: const Text('En iyi kareler'),
        ),
      ]),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(children: [
            Container(
              height: 420,
              color: Colors.black,
              child: video == null
                  ? const Center(
                      child: Text('Önizleme',
                          style: TextStyle(color: Colors.white54)))
                  : ColorFiltered(
                      colorFilter: ColorFilter.matrix(luts[lut]),
                      child: Center(
                        child: AspectRatio(
                          aspectRatio: video!.value.aspectRatio,
                          child: VideoPlayer(video!),
                        ),
                      ),
                    ),
            ),
            const SizedBox(height: 12),
            Text('$status  •  LUT: ${names[lut]}'),
            const SizedBox(height: 12),
            Wrap(spacing: 8, children: [
              ElevatedButton(onPressed: pickVideo, child: const Text('Video seç')),
              ElevatedButton(
                  onPressed: busy ? null : pickMusic,
                  child: const Text('Müzik seç')),
              ElevatedButton(onPressed: play, child: const Text('▶ Oynat')),
              ElevatedButton(onPressed: stop, child: const Text('⏸ Durdur')),
            ]),
          ]),
        ),
      ),
    );
  }
}
