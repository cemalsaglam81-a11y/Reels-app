import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';

void main() => runApp(const ReelsApp());

class ReelsApp extends StatelessWidget {
  const ReelsApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData.dark(useMaterial3: true),
        home: const HomePage(),
      );
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  String? video;
  String? music;

  Future<void> pick(FileType type, bool isVideo) async {
    final r = await FilePicker.platform.pickFiles(type: type);
    if (r == null) return;
    setState(() {
      if (isVideo) {
        video = r.files.single.name;
      } else {
        music = r.files.single.name;
      }
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Reels Studio')),
        body: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              FilledButton.icon(
                onPressed: () => pick(FileType.video, true),
                icon: const Icon(Icons.video_library),
                label: const Text('Video seç'),
              ),
              Text(video ?? 'Seçilmedi'),
              const SizedBox(height: 24),
              FilledButton.icon(
                onPressed: () => pick(FileType.audio, false),
                icon: const Icon(Icons.music_note),
                label: const Text('Müzik seç'),
              ),
              Text(music ?? 'Seçilmedi'),
            ],
          ),
        ),
      );
}
