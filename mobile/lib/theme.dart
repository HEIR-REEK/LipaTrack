import 'package:material_ui/material_ui.dart';

const brandGreen = Color(0xFF08745A);
const brandDark = Color(0xFF063D32);
const brandTint = Color(0xFFE1F5EC);
const ink = Color(0xFF152C26);
const muted = Color(0xFF6D7F78);
const pageBackground = Color(0xFFF5F7F4);
const cardBorder = Color(0xFFE5EBE6);
const accentLime = Color(0xFFD7F36A);
const warmSurface = Color(0xFFFFFEFA);

ThemeData buildTheme() {
  const scheme = ColorScheme(
    brightness: Brightness.light,
    primary: brandGreen,
    onPrimary: Colors.white,
    primaryContainer: brandTint,
    onPrimaryContainer: brandDark,
    secondary: Color(0xFFB4D747),
    onSecondary: brandDark,
    secondaryContainer: Color(0xFFF0F8D9),
    onSecondaryContainer: brandDark,
    tertiary: Color(0xFFD87857),
    onTertiary: Colors.white,
    tertiaryContainer: Color(0xFFFFECE4),
    onTertiaryContainer: Color(0xFF713B28),
    error: Color(0xFFB33E34),
    onError: Colors.white,
    errorContainer: Color(0xFFFFE8E4),
    onErrorContainer: Color(0xFF6E211D),
    surface: warmSurface,
    onSurface: ink,
    surfaceContainerHighest: Color(0xFFEDF2EE),
    onSurfaceVariant: muted,
    outline: Color(0xFFD5DFD8),
    outlineVariant: Color(0xFFE5EBE6),
    shadow: Color(0x1A173B2F),
    scrim: Color(0x66000000),
    inverseSurface: brandDark,
    onInverseSurface: Colors.white,
    inversePrimary: accentLime,
    surfaceTint: brandGreen,
  );

  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: pageBackground,
    splashFactory: InkSparkle.splashFactory,
    textTheme: ThemeData.light().textTheme.apply(
      bodyColor: ink,
      displayColor: ink,
    ).copyWith(
      headlineMedium: const TextStyle(
        color: ink,
        fontSize: 28,
        height: 1.12,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.8,
      ),
      titleLarge: const TextStyle(
        color: ink,
        fontSize: 20,
        height: 1.2,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.3,
      ),
      titleMedium: const TextStyle(
        color: ink,
        fontSize: 16,
        height: 1.25,
        fontWeight: FontWeight.w700,
      ),
      bodyLarge: const TextStyle(fontSize: 16, height: 1.4, color: ink),
      bodyMedium: const TextStyle(fontSize: 14, height: 1.4, color: ink),
      labelLarge: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
    ),
    listTileTheme: const ListTileThemeData(
      minTileHeight: 58,
      minVerticalPadding: 11,
      titleTextStyle: TextStyle(
        fontSize: 15,
        fontWeight: FontWeight.w700,
        color: ink,
      ),
      subtitleTextStyle: TextStyle(fontSize: 13, height: 1.35, color: muted),
      iconColor: brandGreen,
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: pageBackground,
      foregroundColor: ink,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: TextStyle(
        color: ink,
        fontSize: 20,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.4,
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      labelStyle: const TextStyle(color: muted, fontWeight: FontWeight.w500),
      hintStyle: const TextStyle(color: muted),
      helperMaxLines: 3,
      errorMaxLines: 3,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: const BorderSide(color: cardBorder),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: const BorderSide(color: brandGreen, width: 1.6),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: brandGreen,
        foregroundColor: Colors.white,
        minimumSize: const Size.fromHeight(54),
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(17)),
        textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: brandGreen,
        minimumSize: const Size.fromHeight(52),
        side: const BorderSide(color: cardBorder),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        textStyle: const TextStyle(fontWeight: FontWeight.w700),
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      height: 68,
      backgroundColor: Colors.white,
      indicatorColor: brandTint,
      labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => TextStyle(
          fontSize: 11,
          fontWeight: states.contains(WidgetState.selected)
              ? FontWeight.w800
              : FontWeight.w600,
          color: states.contains(WidgetState.selected) ? brandGreen : muted,
        ),
      ),
      iconTheme: WidgetStateProperty.resolveWith(
        (states) => IconThemeData(
          size: 22,
          color: states.contains(WidgetState.selected) ? brandGreen : muted,
        ),
      ),
    ),
    dividerTheme: const DividerThemeData(color: cardBorder, thickness: 1),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: brandDark,
      contentTextStyle: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
  );
}
