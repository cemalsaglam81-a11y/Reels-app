import 'dart:math';
import 'dart:typed_data';

/// Vektörü birim uzunluğa getirir.
Float32List normalize(List<double> v) {
  var s = 0.0;
  for (final x in v) {
    s += x * x;
  }
  final n = s == 0 ? 1.0 : sqrt(s);
  return Float32List.fromList([for (final x in v) x / n]);
}

double _dot(Float32List a, Float32List b) {
  var s = 0.0;
  for (var i = 0; i < a.length; i++) {
    s += a[i] * b[i];
  }
  return s;
}

/// Ortalama benzerlik [threshold] üstünde kaldıkça en yakın grupları birleştirir.
/// Aynı [photo] numarasını taşıyan iki yüz aynı kişi olamaz (-1: kısıt yok).
List<List<int>> cluster(List<Float32List> vecs, List<int> photo, double threshold) {
  final n = vecs.length;
  final groups = <List<int>?>[for (var i = 0; i < n; i++) [i]];
  final sim = [
    for (var i = 0; i < n; i++)
      [
        for (var j = 0; j < n; j++)
          photo[i] >= 0 && photo[i] == photo[j] ? -1e9 : _dot(vecs[i], vecs[j])
      ]
  ];
  while (true) {
    var best = threshold;
    var a = -1, b = -1;
    for (var i = 0; i < n; i++) {
      if (groups[i] == null) continue;
      for (var j = i + 1; j < n; j++) {
        if (groups[j] != null && sim[i][j] >= best) {
          best = sim[i][j];
          a = i;
          b = j;
        }
      }
    }
    if (a < 0) break;
    final na = groups[a]!.length, nb = groups[b]!.length;
    for (var k = 0; k < n; k++) {
      sim[a][k] = sim[k][a] = (sim[a][k] * na + sim[b][k] * nb) / (na + nb);
    }
    groups[a]!.addAll(groups[b]!);
    groups[b] = null;
  }
  return groups.whereType<List<int>>().toList()
    ..sort((x, y) => y.length.compareTo(x.length));
}
