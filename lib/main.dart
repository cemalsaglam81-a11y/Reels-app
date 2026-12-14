import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'package:google_mlkit_image_labeling/google_mlkit_image_labeling.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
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

const _max = 1000;
const _kinds = {Kind.face: 'Yüz', Kind.animal: 'Hayvan', Kind.object: 'Nesne'};

class _HomeState extends State<Home> {
  List<Shot> shots = [];
  bool busy = false;
  bool stop = false;
  Kind? view; // null: tür süzgeci yok
  bool top10 = false;
  String status = '';

  List<Shot> get chosen => shots.where((s) => s.selected).toList();

  void say(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> pick() async {
    final r = await FilePicker.platform.pickFiles(type: FileType.image, allowMultiple: true);
    if (r == null || !mounted) return;
    await add([for (final p in r.paths) if (p != null) Shot(p)]);
  }

  /// Bir albümdeki fotoğrafları (en yeniden başlayarak) topluca ekler.
  Future<void> pickAlbum() async {
    final permission = await PhotoManager.requestPermissionExtend();
    if (!mounted) return;
    if (!permission.hasAccess) {
      say('Galeri izni verilmedi');
      return;
    }
    final albums = await PhotoManager.getAssetPathList(type: RequestType.image);
    final counts = [for (final a in albums) await a.assetCountAsync];
    if (!mounted) return;
    final i = await showModalBottomSheet<int>(
        context: context,
        backgroundColor: kCard,
        builder: (context) => ListView(children: [
              for (var i = 0; i < albums.length; i++)
                ListTile(
                    title: Text(albums[i].name),
                    trailing: Text('${counts[i]}'),
                    onTap: () => Navigator.pop(context, i)),
            ]));
    if (i == null || !mounted) return;
    final room = _max - shots.length;
    if (room <= 0) {
      say('En fazla $_max fotoğraf eklenebilir');
      return;
    }
    setState(() {
      busy = true;
      status = 'Albüm okunuyor';
    });
    final assets = await albums[i]
        .getAssetListRange(start: 0, end: counts[i] < room ? counts[i] : room);
    final list = <Shot>[];
    for (final a in assets) {
      try {
        final file = await a.file;
        if (file != null) list.add(Shot(file.path)..assetId = a.id);
      } catch (_) {}
      if (!mounted) return;
    }
    await add(list);
  }

  Future<void> add(List<Shot> list) async {
    final known = {for (final s in shots) s.path};
    final fresh = list.where((s) => known.add(s.path)).take(_max - shots.length).toList();
    setState(() {
      busy = true;
      stop = false;
    });
    final detector = FaceDetector(
        options: FaceDetectorOptions(
            enableClassification: true,
            performanceMode: FaceDetectorMode.accurate,
            minFaceSize: 0.08));
    final labeler = ImageLabeler(options: ImageLabelerOptions(confidenceThreshold: 0.4));
    final done = <Shot>[];
    var error = '';
    var failed = 0;
    try {
      await WakelockPlus.enable(); // uzun işte ekran kapanmasın
      for (var i = 0; i < fresh.length && !stop && mounted; i++) {
        setState(() => status = 'İnceleniyor ${i + 1} / ${fresh.length}');
        try {
          await analyze(fresh[i], detector, labeler);
          done.add(fresh[i]);
        } catch (e) {
          failed++;
          if (error.isEmpty) error = '$e';
        }
      }
    } finally {
      await detector.close();
      await labeler.close();
      await WakelockPlus.disable();
    }
    if (!mounted) return;
    final all = [...shots, ...done];
    rank(all);
    setState(() {
      shots = all;
      busy = false;
      view = null;
      top10 = true;
      status = '${all.length} fotoğraftan en iyi ${chosen.length} kare seçildi'
          '${failed > 0 ? ' • $failed açılamadı\n$error' : ''}';
    });
  }

  /// Yalnızca bu türün en iyi 30 karesini seçili bırakır.
  void show(Kind? kind) => setState(() {
        view = kind;
        top10 = false;
        if (kind == null) return;
        final top = best(shots, kind).toSet();
        for (final s in shots) {
          s.selected = top.contains(s);
        }
        status = '${_kinds[kind]}: en iyi ${top.length} kare seçildi';
      });

  void showTop() => setState(() {
        view = null;
        top10 = true;
        for (var i = 0; i < shots.length; i++) {
          shots[i].selected = i < 10;
        }
        status = 'En iyi ${chosen.length} kare seçildi';
      });

  Future<void> remove() async {
    final list = chosen;
    final onPhone = [for (final s in list) if (s.assetId != null) s.assetId!];
    final action = await showDialog<String>(
        context: context,
        builder: (context) => AlertDialog(
              title: Text('${list.length} fotoğraf silinsin mi?'),
              content: Text(onPhone.isEmpty
                  ? 'Fotoğraflar uygulamadan kaldırılır, telefondakiler durur.'
                  : '"Telefondan sil" albümden eklenen ${onPhone.length} fotoğrafı galeriden de siler.'),
              actions: [
                TextButton(onPressed: () => Navigator.pop(context), child: const Text('Vazgeç')),
                if (onPhone.isNotEmpty)
                  TextButton(
                      onPressed: () => Navigator.pop(context, 'phone'),
                      child: const Text('Telefondan sil')),
                FilledButton(
                    onPressed: () => Navigator.pop(context, 'list'),
                    child: const Text('Listeden kaldır')),
              ],
            ));
    if (action == null || !mounted) return;
    var gone = list.toSet();
    if (action == 'phone') {
      try {
        final ids = (await PhotoManager.editor.deleteWithIds(onPhone)).toSet();
        gone = list.where((s) => ids.contains(s.assetId)).toSet();
      } catch (e) {
        if (mounted) say('Silinemedi: $e');
        return;
      }
    }
    if (!mounted) return;
    for (final s in gone) {
      s.forgetMask();
    }
    setState(() {
      shots = shots.where((s) => !gone.contains(s)).toList();
      status = '${gone.length} fotoğraf ${action == 'phone' ? 'telefondan silindi' : 'listeden kaldırıldı'}';
    });
  }

  Future<void> saveAll() async {
    final list = chosen;
    setState(() {
      busy = true;
      stop = false;
    });
    var ok = 0;
    try {
      await WakelockPlus.enable();
      for (final s in list) {
        if (stop || !mounted) break;
        setState(() => status = 'Kaydediliyor ${ok + 1} / ${list.length}');
        await s.save();
        ok++;
      }
      status = '$ok fotoğraf 4K olarak galeriye kaydedildi';
    } catch (e) {
      status = 'Kaydedilemedi ($ok kaydedildi): $e';
    } finally {
      await WakelockPlus.disable();
    }
    if (mounted) setState(() => busy = false);
  }

  Future<void> openEditor(List<Shot> list, [int start = 0]) async {
    await Navigator.push(
        context, MaterialPageRoute(builder: (_) => Editor(shots: list, start: start)));
    if (!mounted) return;
    setState(() => busy = true);
    var thumbs = 0;
    for (final s in list) {
      if (thumbs >= 100) break; // bellek sınırı
      if (!s.edit.changed && s.erased == null && s.thumb == null) continue;
      thumbs++;
      try {
        await s.refreshThumb();
      } catch (_) {}
    }
    if (mounted) setState(() => busy = false);
  }

  Widget tile(List<Shot> list, int i) {
    final s = list[i];
    return GestureDetector(
      onTap: busy ? null : () => openEditor(list, i),
      // Basılı tut: tam ekran ve puan ayrıntıları.
      onLongPress: busy
          ? null
          : () async {
              await Navigator.push(context,
                  MaterialPageRoute(builder: (_) => Viewer(shots: list, start: i)));
              setState(() {});
            },
      child: Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(color: kCard, borderRadius: BorderRadius.circular(14)),
        foregroundDecoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: s.selected ? kRed : Colors.transparent, width: 2.5)),
        child: Stack(fit: StackFit.expand, children: [
          if (s.thumb != null)
            RawImage(image: s.thumb, fit: BoxFit.cover)
          else
            RotatedBox(
                quarterTurns: s.turns,
                child: Image.file(File(s.path), fit: BoxFit.cover, cacheWidth: 360)),
          Positioned(
            left: 6,
            bottom: 6,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(color: Colors.black87, borderRadius: BorderRadius.circular(8)),
              // Sıra numarası (tüm fotoğraflar içinde) ve 100 üzerinden puan.
              child: Text.rich(TextSpan(
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
                  children: [
                    TextSpan(
                        text: '#${shots.indexOf(s) + 1}  ', style: const TextStyle(color: kRed)),
                    TextSpan(text: '${(s.score * 100).round()} puan'),
                  ])),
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
                  padding: const EdgeInsets.all(7),
                  child: CircleAvatar(
                      radius: 13,
                      backgroundColor: s.selected ? kRed : Colors.black54,
                      child: Icon(s.selected ? Icons.check : Icons.circle_outlined,
                          color: Colors.white, size: 17)),
                ),
              )),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final count = chosen.length;
    final list = view != null
        ? best(shots, view!)
        : top10
            ? shots.take(10).toList()
            : shots;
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
        actions: [
          if (shots.isNotEmpty) ...[
            IconButton(
                tooltip: 'Klasörle',
                icon: const Icon(Icons.folder_copy_outlined),
                onPressed: busy
                    ? null
                    : () => Navigator.push(
                        context, MaterialPageRoute(builder: (_) => Folders(shots: shots)))),
            IconButton(
                tooltip: 'Seçimi temizle / tümünü seç',
                icon: const Icon(Icons.select_all),
                onPressed: busy
                    ? null
                    : () => setState(() {
                          final on = !list.every((s) => s.selected);
                          for (final s in shots) {
                            s.selected = on && list.contains(s);
                          }
                        })),
            IconButton(
                tooltip: 'Seçilenleri sil',
                icon: const Icon(Icons.delete_outline),
                onPressed: busy || count == 0 ? null : remove),
          ],
        ],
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
          if (busy) ...[
            const LinearProgressIndicator(minHeight: 3),
            TextButton(onPressed: () => stop = true, child: const Text('Durdur')),
          ],
          if (shots.isNotEmpty)
            Wrap(spacing: 6, alignment: WrapAlignment.center, children: [
              ChoiceChip(
                  showCheckmark: false,
                  selectedColor: kRed,
                  label: Text('En iyi ${shots.length < 10 ? shots.length : 10}'),
                  selected: top10,
                  onSelected: busy ? null : (_) => showTop()),
              for (final k in <Kind?>[null, ...Kind.values])
                ChoiceChip(
                    showCheckmark: false,
                    selectedColor: kRed,
                    label: Text(k == null
                        ? 'Tümü ${shots.length}'
                        : '${_kinds[k]} ${best(shots, k).length}'),
                    selected: !top10 && view == k,
                    onSelected: busy ? null : (_) => show(k)),
            ]),
          Expanded(
            child: shots.isEmpty
                ? Center(
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      ClipRRect(
                          borderRadius: BorderRadius.circular(32),
                          child: Image.asset('assets/logo.png', width: 170)),
                      const SizedBox(height: 20),
                      const Text('Fotoğraflarını seç, en iyi kareleri bulayım',
                          style: TextStyle(color: kMute)),
                    ]),
                  )
                : GridView.builder(
                    padding: const EdgeInsets.all(10),
                    gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 3,
                        childAspectRatio: 0.75,
                        mainAxisSpacing: 8,
                        crossAxisSpacing: 8),
                    itemCount: list.length,
                    itemBuilder: (_, i) => tile(list, i),
                  ),
          ),
          const Padding(
            padding: EdgeInsets.only(top: 6),
            child: Text('By Cemal Sağlam',
                style: TextStyle(color: kSilver, letterSpacing: 2, fontStyle: FontStyle.italic)),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
            child: Column(children: [
              Row(children: [
                Expanded(
                    child: FilledButton.icon(
                        onPressed: busy ? null : pick,
                        icon: const Icon(Icons.add_photo_alternate_outlined),
                        label: const Text('Fotoğraf seç'))),
                const SizedBox(width: 8),
                Expanded(
                    child: OutlinedButton.icon(
                        onPressed: busy ? null : pickAlbum,
                        icon: const Icon(Icons.photo_library_outlined),
                        label: const Text('Albümden ekle'))),
              ]),
              if (shots.isNotEmpty) ...[
                const SizedBox(height: 8),
                Row(children: [
                  Expanded(
                      child: FilledButton.icon(
                          onPressed: busy || count == 0 ? null : () => openEditor(chosen),
                          icon: const Icon(Icons.tune),
                          label: Text('Düzenle $count'))),
                  const SizedBox(width: 8),
                  Expanded(
                      child: OutlinedButton.icon(
                          onPressed: busy || count == 0 ? null : saveAll,
                          icon: const Icon(Icons.download),
                          label: Text('4K kaydet $count'))),
                ]),
              ],
            ]),
          ),
        ]),
      ),
    );
  }
}
