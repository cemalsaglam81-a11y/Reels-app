import 'dart:math';

typedef Rgb = List<double>;

double _c(double v) => v < 0 ? 0 : (v > 1 ? 1 : v);
double _lum(Rgb c) => .2126 * c[0] + .7152 * c[1] + .0722 * c[2];
double _s(double v, double k) => v + (v * v * (3 - 2 * v) - v) * k;
Rgb _curve(Rgb c, double k) => [for (final v in c) _s(_c(v), k)];
Rgb _sat(Rgb c, double s) {
  final l = _lum(c);
  return [for (final v in c) l + (v - l) * s];
}

/// Gölgelere ve parlak alanlara ayrı renk verir.
Rgb _split(Rgb c, Rgb sh, Rgb hi) {
  final l = _lum(c), a = (1 - l) * (1 - l), b = l * l;
  return [for (var i = 0; i < 3; i++) c[i] + sh[i] * a * (l * .6 + .4) + hi[i] * b];
}

Rgb _gain(Rgb c, double r, double g, double b) => [c[0] * r, c[1] * g, c[2] * b];
Rgb _lift(Rgb c, double lift, double gain) => [for (final v in c) v * gain + lift];
Rgb _gray(double v) => [v, v, v];

class Look {
  const Look(this.name, this.fn);
  final String name;
  final Rgb Function(Rgb) fn;
}

final looks = <Look>[
  Look('Orijinal', (c) => c),
  Look('Sinema', (c) => _split(_sat(_curve(c, .5), .95), [-.1, .03, .11], [.12, .03, -.11])),
  Look('Altın saat', (c) => _split(_gain(c, 1.08, 1.01, .84), [.05, 0, -.02], [.06, .03, -.05])),
  Look('Sıcak film', (c) => _lift(_split(_sat(c, .88), [.04, .02, -.01], [.05, .02, -.06]), .06, .9)),
  Look('Kuzey', (c) => _split(_sat(_curve(c, .25), .78), [-.03, .01, .08], [-.03, .01, .05])),
  Look('Canlı', (c) => _sat(_curve(c, .45), 1.28)),
  Look('Pastel', (c) => [for (final v in _sat(c, .82)) pow(_c(v), .82) * .88 + .09]),
  Look('Zümrüt', (c) => _split(_curve(_gain(c, .94, 1.01, .95), .35), [-.03, .05, .02], [.05, .02, -.04])),
  Look('Gece', (c) => _split(_lift(_curve(c, .4), 0, .94), [.04, -.02, .12], [.07, -.02, .05])),
  Look('Sahne', (c) => _split(_sat(_curve(c, .6), 1.15), [.02, -.02, .08], [.04, .0, -.02])),
  Look('Spor', (c) => _sat(_curve(_lift(c, -.02, 1.06), .55), 1.18)),
  Look('Portre', (c) => _split(_sat(_lift(c, .025, .97), .96), [.02, .0, .01], [.04, .01, -.02])),
  Look('Şeftali', (c) => _split(_lift(_sat(c, .9), .04, .95), [.05, .0, .02], [.07, .02, -.02])),
  Look('Turkuaz', (c) => _split(_curve(c, .3), [-.08, .05, .06], [.02, .0, -.02])),
  Look('Kırmızı gece', (c) => _split(_curve(_gain(c, 1.06, .95, .95), .45), [.08, -.03, -.02], [.05, -.01, -.02])),
  Look('Gün batımı', (c) => _split(_sat(_curve(_gain(c, 1.07, .98, .9), .3), 1.08), [.04, -.02, .07], [.09, .01, -.07])),
  Look('Mat', (c) => _lift(_sat(c, .85), .1, .82)),
  Look('Retro', (c) => _split(_lift(_sat(c, .75), .07, .88), [.0, .04, .06], [.08, .05, -.08])),
  Look('S/B klasik', (c) => _gray(_s(_lum(c), .35))),
  Look('S/B sert', (c) => _gray(_s(_s(_c(c[0] * .5 + c[1] * .4 + c[2] * .1), 1), .4))),
  Look('Sepya', (c) {
    final v = _s(_lum(c), .2);
    return [v * 1.08 + .03, v * .96 + .01, v * .78];
  }),
];
