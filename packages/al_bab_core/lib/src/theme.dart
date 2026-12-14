import 'package:material_ui/material_ui.dart';
import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;

const albabGreen = Color(0xFF0F7B5F);
const albabOrange = Color(0xFFF29E38);

ThemeData albabTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: albabGreen,
    secondary: albabOrange,
  );
  return ThemeData(
    colorScheme: scheme,
    useMaterial3: true,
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
