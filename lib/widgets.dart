import 'package:flutter/material.dart';
import 'theme.dart';

const kBackdrop = BoxDecoration(
    gradient: RadialGradient(
        center: Alignment(0, -1.1), radius: 1.3, colors: [Color(0xFF2A0D12), kBg]));

/// Puanı renkli bir halka içinde gösterir.
class ScoreRing extends StatelessWidget {
  const ScoreRing(this.score, {super.key, this.size = 36});
  final double score, size;

  @override
  Widget build(BuildContext context) {
    final color = score >= 0.75
        ? const Color(0xFF38D98A)
        : score >= 0.5
            ? const Color(0xFFFFC04D)
            : kRed;
    return Container(
      width: size,
      height: size,
      decoration: const BoxDecoration(shape: BoxShape.circle, color: Colors.black87),
      child: Stack(alignment: Alignment.center, children: [
        SizedBox.square(
            dimension: size - 4,
            child: CircularProgressIndicator(
                value: score, strokeWidth: 3, color: color, backgroundColor: Colors.white12)),
        Text('${(score * 100).round()}',
            style: TextStyle(fontSize: size * 0.34, fontWeight: FontWeight.w800)),
      ]),
    );
  }
}

/// Alttaki yuvarlak köşeli işlem paneli.
class ActionPanel extends StatelessWidget {
  const ActionPanel({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
        decoration: const BoxDecoration(
            color: kCard,
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
            border: Border(top: BorderSide(color: Color(0x33FF1F1F))),
            boxShadow: [BoxShadow(color: Colors.black54, blurRadius: 16)]),
        child: Column(mainAxisSize: MainAxisSize.min, children: children),
      );
}

class ActionTile extends StatelessWidget {
  const ActionTile({super.key, required this.icon, required this.label, required this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Expanded(
        child: Opacity(
          opacity: onTap == null ? 0.35 : 1,
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Column(children: [
                Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(15),
                      gradient: const LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [Color(0xFF34323B), Color(0xFF1D1C22)]),
                      border: Border.all(color: Colors.white10)),
                  child: Icon(icon, color: kSilver),
                ),
                const SizedBox(height: 6),
                Text(label, style: const TextStyle(fontSize: 12, color: kSilver)),
              ]),
            ),
          ),
        ),
      );
}

class GradientButton extends StatelessWidget {
  const GradientButton({super.key, required this.icon, required this.label, required this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Opacity(
        opacity: onTap == null ? 0.4 : 1,
        child: DecoratedBox(
          decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              gradient: const LinearGradient(colors: [Color(0xFFFF3B3B), Color(0xFFB80D1E)]),
              boxShadow: const [
                BoxShadow(color: Color(0x55FF1F1F), blurRadius: 14, offset: Offset(0, 3))
              ]),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: onTap,
              child: SizedBox(
                height: 48,
                child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Icon(icon, size: 20, color: Colors.white),
                  const SizedBox(width: 8),
                  Text(label,
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                ]),
              ),
            ),
          ),
        ),
      );
}

/// İlk açılış ekranı.
class EmptyState extends StatelessWidget {
  const EmptyState({super.key});

  @override
  Widget build(BuildContext context) => Center(
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(34), boxShadow: const [
                BoxShadow(color: Color(0x66FF1F1F), blurRadius: 45, spreadRadius: 2)
              ]),
              child: ClipRRect(
                  borderRadius: BorderRadius.circular(34),
                  child: Image.asset('assets/logo.png', width: 164)),
            ),
            const SizedBox(height: 28),
            const Text('En iyi karelerini bul',
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
            const SizedBox(height: 8),
            const Text('Seç • Puanla • Ayıkla • Düzenle',
                style: TextStyle(color: kMute, letterSpacing: 1)),
          ]),
        ),
      );
}
