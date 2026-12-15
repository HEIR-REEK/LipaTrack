import 'package:material_ui/material_ui.dart';

const brandGreen = Color(0xFF00684E);
const brandDark = Color(0xFF123D30);
const brandTint = Color(0xFFDEF7ED);
const ink = Color(0xFF102D24);
const muted = Color(0xFF4B645A);
const pageBackground = Color(0xFFF3F7F5);
const cardBorder = Color(0xFFD4E2DA);

ThemeData buildTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: brandGreen,
    brightness: Brightness.light,
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: pageBackground,
    textTheme: ThemeData.light()
        .textTheme
        .apply(bodyColor: ink, displayColor: ink)
        .copyWith(
          bodyLarge: const TextStyle(fontSize: 17, height: 1.35, color: ink),
          bodyMedium: const TextStyle(fontSize: 16, height: 1.35, color: ink),
        ),
    listTileTheme: const ListTileThemeData(
      minTileHeight: 56,
      minVerticalPadding: 10,
      titleTextStyle:
          TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: ink),
      subtitleTextStyle: TextStyle(fontSize: 14, height: 1.35, color: muted),
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: pageBackground,
      foregroundColor: ink,
      elevation: 0,
      centerTitle: false,
    ),
    inputDecorationTheme: const InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      labelStyle: TextStyle(color: muted),
      hintStyle: TextStyle(color: muted),
      helperMaxLines: 3,
      errorMaxLines: 3,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.all(Radius.circular(12)),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.all(Radius.circular(12)),
        borderSide: BorderSide(color: cardBorder),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.all(Radius.circular(12)),
        borderSide: BorderSide(color: brandGreen, width: 2),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: brandGreen,
        foregroundColor: Colors.white,
        minimumSize: const Size.fromHeight(52),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: Colors.white,
      indicatorColor: brandTint,
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => TextStyle(
          fontSize: 13,
          fontWeight: states.contains(WidgetState.selected)
              ? FontWeight.w700
              : FontWeight.w500,
          color: states.contains(WidgetState.selected) ? brandGreen : muted,
        ),
      ),
      iconTheme: WidgetStateProperty.resolveWith(
        (states) => IconThemeData(
          color: states.contains(WidgetState.selected) ? brandGreen : muted,
        ),
      ),
    ),
    dividerTheme: const DividerThemeData(color: Color(0xFFE8EFEC)),
  );
}
