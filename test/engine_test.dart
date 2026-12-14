import 'dart:async';
import 'dart:io';

import 'package:cemoxsound/engine.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('arayüz geri çağrısı arka plan isolate\'ine gönderilmez', () async {
    final unsendable = Completer<void>();
    // Dosya yok: isolate başlarsa dosya hatası gelir, "unsendable" hatası gelmez.
    await expectLater(
      process(const Job('/yok.f32', '/yok.out', '/yok.onnx', 48000, 0, true),
          (p, s) => unsendable.complete()),
      throwsA(isA<FileSystemException>()),
    );
  });
}
