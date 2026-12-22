import 'package:flutter/material.dart';

/// Thème de l'appli : le vert de l'échiquier, des cartes plates et arrondies.
ThemeData appTheme(Brightness brightness) {
  final scheme = ColorScheme.fromSeed(seedColor: const Color(0xFF3D6B4F), brightness: brightness);
  // Tailles explicites : le texte d'un `ThemeData` n'a pas encore les siennes.
  final font = ThemeData(brightness: brightness).textTheme.titleLarge?.fontFamily;
  return ThemeData(
    colorScheme: scheme,
    scaffoldBackgroundColor: scheme.surface,
    cardTheme: CardThemeData(
      elevation: 0,
      color: scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: scheme.surface,
      scrolledUnderElevation: 0,
      titleTextStyle: TextStyle(
        fontFamily: font,
        fontSize: 22,
        fontWeight: FontWeight.w700,
        color: scheme.onSurface,
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: scheme.surfaceContainerLow,
      labelTextStyle: WidgetStatePropertyAll(
        TextStyle(fontFamily: font, fontSize: 11, fontWeight: FontWeight.w500, color: scheme.onSurface),
      ),
    ),
  );
}
