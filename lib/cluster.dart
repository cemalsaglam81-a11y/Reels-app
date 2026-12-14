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
  final near = List.filled(n, -1); // her grubun sağındaki en benzer grup
  void find(int i) {
    near[i] = -1;
    var best = threshold;
    for (var j = i + 1; j < n; j++) {
      if (groups[j] != null && sim[i][j] >= best) {
        best = sim[i][j];
        near[i] = j;
      }
    }
  }

  for (var i = 0; i < n; i++) {
    find(i);
  }
  while (true) {
    var a = -1;
    for (var i = 0; i < n; i++) {
      if (groups[i] != null && near[i] >= 0 && (a < 0 || sim[i][near[i]] > sim[a][near[a]])) a = i;
    }
    if (a < 0) break;
    final b = near[a];
    final na = groups[a]!.length, nb = groups[b]!.length;
    for (var k = 0; k < n; k++) {
      sim[a][k] = sim[k][a] = (sim[a][k] * na + sim[b][k] * nb) / (na + nb);
    }
    groups[a]!.addAll(groups[b]!);
    groups[b] = null;
    for (var i = 0; i < n; i++) {
      if (groups[i] == null) continue;
      if (i == a || near[i] == a || near[i] == b) {
        find(i);
      } else if (i < a && sim[i][a] >= threshold && (near[i] < 0 || sim[i][a] > sim[i][near[i]])) {
        near[i] = a;
      }
    }
  }
  return groups.whereType<List<int>>().toList()
    ..sort((x, y) => y.length.compareTo(x.length));
}
