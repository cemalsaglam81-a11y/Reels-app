// Ağır işlem ayrı bir isolate içinde çalışır; arayüz donmaz.
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:sherpa_onnx/sherpa_onnx.dart' as so;

import 'dsp.dart';

class Job {
  final String input, output, model;
  final int sampleRate;
  final double limitDb; // 0 = sınırsız temizleme
  final bool repair;
  const Job(this.input, this.output, this.model, this.sampleRate, this.limitDb, this.repair);
}

Future<void> process(Job job, void Function(double, String) onProgress) async {
  final port = ReceivePort();
  port.listen((m) => onProgress(m[0] as double, m[1] as String));
  try {
    await _spawn(job, port.sendPort);
  } finally {
    port.close();
  }
}

// Ayrı fonksiyon: closure yalnızca gönderilebilir job ve send'i yakalar,
// arayüzdeki onProgress geri çağrısını yakalamaz.
Future<void> _spawn(Job job, SendPort send) => Isolate.run(() => _work(job, send));

void _work(Job job, SendPort send) {
  final bytes = File(job.input).readAsBytesSync();
  final x = Float32List.fromList(bytes.buffer.asFloat32List(0, bytes.length ~/ 4));
  if (x.isEmpty) throw Exception('Ses bulunamadı');
  final sr = job.sampleRate;

  send.send([0.05, 'Mikrofon hataları onarılıyor']);
  removeDc(x, sr);
  if (job.repair) {
    declip(x);
    declick(x, sr);
  }

  send.send([0.1, 'Yapay zekâ gürültüyü temizliyor']);
  so.initBindings();
  final denoiser = so.OfflineSpeechDenoiser(so.OfflineSpeechDenoiserConfig(
    model: so.OfflineSpeechDenoiserModelConfig(
      dpdfnet: so.OfflineSpeechDenoiserDpdfNetModelConfig(
          model: job.model, attenuationLimitDb: job.limitDb),
      numThreads: min(4, max(1, Platform.numberOfProcessors ~/ 2)),
      debug: false,
    ),
  ));
  const outRate = 48000;
  final out = Float32List((x.length * outRate / sr).round());
  final chunk = sr * 20, lap = sr;
  try {
    for (var s = 0; s < x.length; s += chunk - lap) {
      final e = min(s + chunk, x.length);
      final r = denoiser.run(samples: Float32List.sublistView(x, s, e), sampleRate: sr);
      if (r.samples.isEmpty) throw Exception('Model ses üretemedi');
      final at = (s * outRate / sr).round();
      overlapAdd(out, r.samples, at, outRate ~/ 2);
      send.send([0.1 + 0.65 * e / x.length, 'Yapay zekâ gürültüyü temizliyor']);
      if (e == x.length) break;
    }
  } finally {
    denoiser.free();
  }

  send.send([0.8, 'Stüdyo tonu ve ses seviyesi ayarlanıyor']);
  master(out, outRate, repair: job.repair);
  File(job.output).writeAsBytesSync(out.buffer.asUint8List());
}
