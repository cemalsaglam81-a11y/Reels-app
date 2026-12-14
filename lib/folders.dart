import 'package:flutter/material.dart';
import 'package:gal/gal.dart';
import 'classify.dart';
import 'cluster.dart';
import 'shot.dart';
import 'theme.dart';
import 'viewer.dart';

class Folder {
  Folder(this.name, this.kind, this.items);
  String name;
  final Kind kind;
  final List<Item> items;
  List<Shot> get shots => {for (final i in items) i.shot}.toList();
}

const _titles = {Kind.face: 'Kişiler', Kind.animal: 'Hayvanlar', Kind.object: 'Nesneler'};
const _prefix = {Kind.face: 'Kişi', Kind.animal: 'Hayvan', Kind.object: 'Nesne'};

String _letter(int i) =>
    i < 26 ? String.fromCharCode(65 + i) : '${_letter(i ~/ 26 - 1)}${_letter(i % 26)}';

/// Yüzleri, hayvanları ve nesneleri benzerliğe göre klasörler.
class Folders extends StatefulWidget {
  const Folders({super.key, required this.shots});
  final List<Shot> shots;
  @override
  State<Folders> createState() => _FoldersState();
}

class _FoldersState extends State<Folders> {
  final items = <Item>[];
  var folders = <Folder>[];
  double faceLimit = 0.6, lookLimit = 0.65;
  bool busy = true;
  String status = 'Modeller yükleniyor';

  @override
  void initState() {
    super.initState();
    run();
  }

  Future<void> run() async {
    Classifier? c;
    var failed = 0;
    var error = '';
    try {
      c = await Classifier.create();
      for (var i = 0; i < widget.shots.length; i++) {
        if (!mounted) break;
        setState(() => status = 'Ayırt ediliyor ${i + 1} / ${widget.shots.length}');
        try {
          items.addAll(await c.scan(widget.shots[i], i));
        } catch (e) {
          failed++;
          if (error.isEmpty) error = '$e';
        }
      }
      status = [
        if (failed > 0) '$failed fotoğraf işlenemedi: $error',
        c.warning,
      ].where((s) => s.isNotEmpty).join('\n');
    } catch (e) {
      status = 'Klasörlenemedi: $e';
    }
    await c?.close();
    if (!mounted) return;
    busy = false;
    group();
  }

  void group() {
    final out = <Folder>[];
    for (final kind in Kind.values) {
      final list = items.where((i) => i.kind == kind).toList();
      final groups = cluster(
          [for (final i in list) i.vec],
          [for (final i in list) kind == Kind.face ? i.photo : -1],
          kind == Kind.face ? faceLimit : lookLimit);
      for (var g = 0; g < groups.length; g++) {
        out.add(Folder('${_prefix[kind]} ${_letter(g)}', kind, [for (final i in groups[g]) list[i]]));
      }
    }
    setState(() => folders = out);
  }

  void say(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> save(List<Folder> list) async {
    setState(() => busy = true);
    try {
      if (!await Gal.hasAccess(toAlbum: true)) await Gal.requestAccess(toAlbum: true);
      var n = 0;
      for (final f in list) {
        for (final s in f.shots) {
          if (mounted) setState(() => status = '${f.name} kaydediliyor (${++n})');
          await s.save(album: 'CemoXframe ${f.name}');
        }
      }
      status = '';
      if (mounted) say('${list.length} klasör galeriye kaydedildi');
    } catch (e) {
      status = 'Kaydedilemedi: $e';
    }
    if (mounted) setState(() => busy = false);
  }

  Widget slider(String name, double value, ValueChanged<double> set) => Row(children: [
        SizedBox(width: 110, child: Text(name, style: const TextStyle(color: kMute, fontSize: 13))),
        Expanded(
            child: Slider(
                min: 0.3,
                max: 0.9,
                value: value,
                onChanged: busy ? null : (v) => setState(() => set(v)),
                onChangeEnd: (_) => group())),
      ]);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Klasörler'), actions: [
        IconButton(
            tooltip: 'Tüm klasörleri kaydet',
            icon: const Icon(Icons.download),
            onPressed: busy || folders.isEmpty ? null : () => save(folders)),
      ]),
      body: SafeArea(
        child: Column(children: [
          if (busy) const LinearProgressIndicator(minHeight: 3),
          if (status.isNotEmpty)
            Padding(
                padding: const EdgeInsets.all(8),
                child: Text(status,
                    maxLines: 4,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: kMute))),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(children: [
              slider('Yüz ayrımı', faceLimit, (v) => faceLimit = v),
              slider('Hayvan/nesne', lookLimit, (v) => lookLimit = v),
              const Text('Farklılar karışıyorsa sağa, aynılar bölünüyorsa sola kaydır',
                  style: TextStyle(color: kMute, fontSize: 11)),
            ]),
          ),
          Expanded(
            child: ListView(padding: const EdgeInsets.all(12), children: [
              for (final kind in Kind.values)
                if (folders.any((f) => f.kind == kind)) ...[
                  Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text(_titles[kind]!,
                          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800))),
                  for (final f in folders.where((f) => f.kind == kind))
                    Card(
                      color: kCard,
                      child: ListTile(
                        leading: ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: Image.memory(f.items.first.crop,
                                width: 52, height: 52, fit: BoxFit.cover)),
                        title: Text(f.name),
                        subtitle: Text('${f.shots.length} fotoğraf'),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () async {
                          await Navigator.push(
                              context,
                              MaterialPageRoute(
                                  builder: (_) =>
                                      FolderPage(folder: f, onSave: () => save([f]))));
                          setState(() {});
                        },
                      ),
                    ),
                ],
            ]),
          ),
        ]),
      ),
    );
  }
}

class FolderPage extends StatefulWidget {
  const FolderPage({super.key, required this.folder, required this.onSave});
  final Folder folder;
  final VoidCallback onSave;
  @override
  State<FolderPage> createState() => _FolderPageState();
}

class _FolderPageState extends State<FolderPage> {
  Future<void> rename() async {
    var text = widget.folder.name;
    final name = await showDialog<String>(
        context: context,
        builder: (context) => AlertDialog(
              title: const Text('Klasör adı'),
              content: TextFormField(
                  initialValue: text, autofocus: true, onChanged: (v) => text = v),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(context, text), child: const Text('Tamam'))
              ],
            ));
    if (name != null && name.trim().isNotEmpty && mounted) {
      setState(() => widget.folder.name = name.trim());
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = widget.folder.items;
    final shots = widget.folder.shots;
    return Scaffold(
      appBar: AppBar(title: Text(widget.folder.name), actions: [
        IconButton(tooltip: 'Ad ver', icon: const Icon(Icons.edit_outlined), onPressed: rename),
        IconButton(
            tooltip: 'Galeriye kaydet',
            icon: const Icon(Icons.download),
            onPressed: () {
              Navigator.pop(context);
              widget.onSave();
            }),
      ]),
      body: GridView.builder(
        padding: const EdgeInsets.all(10),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 3, mainAxisSpacing: 8, crossAxisSpacing: 8),
        itemCount: items.length,
        itemBuilder: (_, i) => GestureDetector(
          onTap: () => Navigator.push(
              context,
              MaterialPageRoute(
                  builder: (_) => Viewer(shots: shots, start: shots.indexOf(items[i].shot)))),
          child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Image.memory(items[i].crop, fit: BoxFit.cover)),
        ),
      ),
    );
  }
}
