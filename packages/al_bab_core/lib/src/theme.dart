import 'package:material_ui/material_ui.dart';
import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;

/// Official QWK identity (2026-12-16): Royal Purple + Electric Lime.
const qwkPurple = Color(0xFF3B0764);
const qwkPurpleLight = Color(0xFF6D28D9);
const qwkLime = Color(0xFFA3E635);
const qwkNeon = Color(0xFFCCFF00);
const qwkSilver = Color(0xFFD4D4DC);

// Old names kept so existing code keeps compiling; they now hold the brand.
const albabGreen = qwkPurple;
const albabOrange = qwkLime;

ThemeData albabTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: qwkPurple,
    primary: qwkPurple,
    onPrimary: Colors.white,
    secondary: qwkLime,
    onSecondary: qwkPurple,
    tertiary: qwkPurpleLight,
  );
  return ThemeData(
    colorScheme: scheme,
    useMaterial3: true,
    appBarTheme: const AppBarTheme(
      backgroundColor: qwkPurple,
      foregroundColor: Colors.white,
    ),
    inputDecorationTheme: const InputDecorationTheme(
      border: OutlineInputBorder(),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
    ),
  );
}

/// Arabic, right-to-left, for every app.
const albabLocale = Locale('ar', 'IQ');
const albabLocalizations = <LocalizationsDelegate<dynamic>>[
  GlobalMaterialLocalizations.delegate,
  GlobalWidgetsLocalizations.delegate,
  GlobalCupertinoLocalizations.delegate,
];
const albabSupportedLocales = [Locale('ar', 'IQ'), Locale('ar')];
