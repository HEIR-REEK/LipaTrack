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
const brandMid = Color(0xFF0B9A74);
const brandDeep = Color(0xFF042F27);

/// Deep-green hero gradient used on the sign-in and Home headers.
const brandGradient = LinearGradient(
  begin: Alignment.topLeft,
  end: Alignment.bottomRight,
  colors: [brandDeep, Color(0xFF07604B), brandGreen],
);

/// Two-layer soft shadow that gives cards depth without looking heavy.
const softShadow = <BoxShadow>[
  BoxShadow(color: Color(0x140D3B2D), blurRadius: 24, offset: Offset(0, 8)),
  BoxShadow(color: Color(0x0A0D3B2D), blurRadius: 3, offset: Offset(0, 1)),
];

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
      prefixIconColor: muted,
      contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 17),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: const BorderSide(color: Color(0xFFDDE6E0)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: const BorderSide(color: brandGreen, width: 2),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: const BorderSide(color: Color(0xFFB33E34)),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: const BorderSide(color: Color(0xFFB33E34), width: 2),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: brandGreen,
        foregroundColor: Colors.white,
        minimumSize: const Size.fromHeight(56),
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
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
      height: 70,
      elevation: 0,
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      indicatorColor: brandTint,
      indicatorShape: const StadiumBorder(),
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
    progressIndicatorTheme: const ProgressIndicatorThemeData(
      color: brandGreen,
      linearTrackColor: Color(0xFFE3ECE6),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (states) =>
            states.contains(WidgetState.selected) ? Colors.white : muted,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? brandGreen
            : const Color(0xFFE3ECE6),
      ),
      trackOutlineColor: WidgetStateProperty.all(Colors.transparent),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: Colors.white,
      selectedColor: brandTint,
      side: const BorderSide(color: cardBorder),
      shape: const StadiumBorder(),
      labelStyle: const TextStyle(fontWeight: FontWeight.w700, color: ink),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: brandGreen,
      foregroundColor: Colors.white,
      elevation: 4,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: brandDark,
      contentTextStyle: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
  );
}
