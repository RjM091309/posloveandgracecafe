import 'package:flutter/material.dart';

abstract final class C {
  static const bg = Color(0xFFF8F7F4);
  static const surface = Color(0xFFFFFFFF);
  static const sunken = Color(0xFFF7F6F2);
  static const ink = Color(0xFF14231C);
  static const muted = Color(0xFF5E605A);
  static const line = Color(0xFFDBD8D0);
  static const pine = Color(0xFF17513D);
  static const pineSoft = Color(0xFFDCEAE2);
  static const mango = Color(0xFFF2B33D);
  static const mangoSoft = Color(0xFFFCEFD2);
  static const mangoInk = Color(0xFF6E4700);
  static const red = Color(0xFFB2372A);
  static const redSoft = Color(0xFFF9E1DD);
}

const tabular = [FontFeature.tabularFigures()];

abstract final class T {
  static const title = TextStyle(fontSize: 22, fontWeight: FontWeight.w700, letterSpacing: -.4, color: C.ink);
  static const heading = TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: C.ink);
  static const body = TextStyle(fontSize: 14, color: C.ink);
  static const strong = TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: C.ink);
  static const small = TextStyle(fontSize: 12.5, height: 1.35, color: C.muted);
  static const money = TextStyle(fontSize: 14, fontWeight: FontWeight.w600, fontFeatures: tabular, color: C.ink);
  static const bigMoney = TextStyle(fontSize: 34, fontWeight: FontWeight.w700, letterSpacing: -1, height: 1.15, fontFeatures: tabular, color: C.ink);
}

ThemeData cafeTheme() {
  final scheme = ColorScheme.fromSeed(seedColor: C.pine).copyWith(
    primary: C.pine,
    onPrimary: Colors.white,
    secondaryContainer: C.pineSoft,
    onSecondaryContainer: C.pine,
    surface: C.surface,
    onSurface: C.ink,
    onSurfaceVariant: C.muted,
    outline: C.line,
    outlineVariant: C.line,
    error: C.red,
  );
  final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(4));
  final border = OutlineInputBorder(
    borderRadius: BorderRadius.circular(4),
    borderSide: const BorderSide(color: C.line),
  );
  const label = TextStyle(fontFamily: 'BeVietnamPro', fontSize: 14, fontWeight: FontWeight.w600);
  return ThemeData(
    colorScheme: scheme,
    fontFamily: 'BeVietnamPro',
    scaffoldBackgroundColor: C.bg,
    // Touch feedback is a faint tint of the brand green.
    splashFactory: InkRipple.splashFactory,
    splashColor: const Color(0x1417513D),
    highlightColor: const Color(0x0A17513D),
    hoverColor: const Color(0x0817513D),
    focusColor: const Color(0x1417513D),
    // Full-size touch targets everywhere, including web and Windows.
    visualDensity: VisualDensity.standard,
    dividerTheme: const DividerThemeData(color: C.line, space: 1, thickness: 1),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(minimumSize: const Size(48, 48), shape: shape, textStyle: label),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(48, 48),
        shape: shape,
        textStyle: label,
        foregroundColor: C.ink,
        backgroundColor: C.surface,
        side: const BorderSide(color: C.line),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(minimumSize: const Size(48, 44), shape: shape, textStyle: label),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: SegmentedButton.styleFrom(
        // SegmentedButton ignores minimumSize. 14 + 20 + 14 matches the 48 px
        // height of buttons and text fields.
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
        shape: shape,
        textStyle: label.copyWith(height: 20 / 14),
        side: const BorderSide(color: C.line),
        selectedBackgroundColor: C.pineSoft,
        selectedForegroundColor: C.pine,
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: C.sunken,
      border: border,
      enabledBorder: border,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: C.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
      titleTextStyle: T.title.copyWith(fontFamily: 'BeVietnamPro', fontSize: 19),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: C.ink,
      width: 360,
      shape: shape,
    ),
  );
}
