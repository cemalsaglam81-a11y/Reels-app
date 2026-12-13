import 'dart:async';
import 'dart:io';
import 'package:audio_waveforms/audio_waveforms.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';
import 'best_shots.dart';
import 'theme.dart';

void main() => runApp(MaterialApp(
    title: 'Cemobestframe',
    theme: appTheme,
    debugShowCheckedModeBanner: false,
    home: const Studio()));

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

  void openBest() {
    stop();
    Navigator.push(
        context,
        MaterialPageRoute(
            builder: (_) => BestShots(names: names, luts: luts)));
  }

  @override
  Widget build(BuildContext context) {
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
                TextSpan(
                    text: 'best',
                    style:
                        TextStyle(color: kRed, fontWeight: FontWeight.w800)),
                TextSpan(text: 'frame'),
              ])),
        ]),
      ),
      body: SafeArea(
        child: ListView(padding: const EdgeInsets.all(16), children: [
          InkWell(
            onTap: openBest,
            borderRadius: BorderRadius.circular(20),
            child: Ink(
              decoration: glow,
              padding: const EdgeInsets.all(18),
              child: const Row(children: [
                Icon(Icons.auto_awesome, color: kRed, size: 34),
                SizedBox(width: 14),
                Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('En iyi kareler',
                            style: TextStyle(
                                fontSize: 19, fontWeight: FontWeight.w700)),
                        Text('Yüzleri bulur, en iyi fotoğrafları seçer',
                            style: TextStyle(color: kMute)),
                      ]),
                ),
                Icon(Icons.chevron_right),
              ]),
            ),
          ),
          const SizedBox(height: 24),
          const Text('REELS',
              style: TextStyle(
                  color: kMute, letterSpacing: 4, fontWeight: FontWeight.w600)),
          const SizedBox(height: 10),
          Container(
            height: 360,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
                color: Colors.black,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: const Color(0xFF2A282F))),
            child: video == null
                ? const Center(
                    child: Icon(Icons.movie_outlined, color: kMute, size: 56))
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
          const SizedBox(height: 10),
          Text('$status  •  LUT: ${names[lut]}',
              textAlign: TextAlign.center,
              style: const TextStyle(color: kMute)),
          const SizedBox(height: 14),
          Row(children: [
            Expanded(
                child: OutlinedButton.icon(
                    onPressed: pickVideo,
                    icon: const Icon(Icons.video_library_outlined),
                    label: const Text('Video'))),
            const SizedBox(width: 10),
            Expanded(
                child: OutlinedButton.icon(
                    onPressed: busy ? null : pickMusic,
                    icon: const Icon(Icons.music_note),
                    label: const Text('Müzik'))),
          ]),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(
                child: FilledButton.icon(
                    onPressed: play,
                    icon: const Icon(Icons.play_arrow),
                    label: const Text('Oynat'))),
            const SizedBox(width: 10),
            OutlinedButton(onPressed: stop, child: const Icon(Icons.pause)),
          ]),
        ]),
      ),
    );
  }
}
