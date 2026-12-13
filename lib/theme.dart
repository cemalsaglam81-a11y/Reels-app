import 'package:flutter/material.dart';

const kBg = Color(0xFF0D0C0F);
const kCard = Color(0xFF17161A);
const kRed = Color(0xFFFF1F1F);
const kSilver = Color(0xFFE6E6EA);
const kMute = Color(0xFF8E8D95);

final appTheme = ThemeData(
  brightness: Brightness.dark,
  scaffoldBackgroundColor: kBg,
  colorScheme: const ColorScheme.dark(
      primary: kRed, onPrimary: Colors.white, surface: kCard, onSurface: kSilver),
  appBarTheme: const AppBarTheme(
      backgroundColor: kBg, surfaceTintColor: Colors.transparent),
  filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
          minimumSize: const Size(0, 50),
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14)))),
  outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
          foregroundColor: kSilver,
          side: const BorderSide(color: Color(0xFF38363F)),
          minimumSize: const Size(0, 50),
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14)))),
);

/// Kırmızı parıltılı çerçeve: logodaki kenar çizgisi.
final glow = BoxDecoration(
  color: kCard,
  borderRadius: BorderRadius.circular(20),
  border: Border.all(color: kRed.withOpacity(0.7)),
  boxShadow: [BoxShadow(color: kRed.withOpacity(0.25), blurRadius: 18)],
);
