import 'package:flutter/material.dart';

/// Mesa Plus: beyaz ve grafit yüzeyler, seçim ve eylemler için mürekkep mavisi.
abstract final class AppTheme {
  static const brand = Color(0xff205bc4);
  static const _darkRaised = Color(0xff24282f);
  static ThemeData light() => _build(_scheme(Brightness.light));
  static ThemeData dark() => _build(_scheme(Brightness.dark));

  static ColorScheme _scheme(Brightness brightness) {
    final dark = brightness == Brightness.dark;
    final surface = dark ? const Color(0xff15181d) : Colors.white;
    final raised = dark ? _darkRaised : const Color(0xfff2f5f8);
    final pale = dark ? const Color(0xff1d355b) : const Color(0xffe6efff);
    final accent = dark ? const Color(0xff91bcff) : brand;
    return ColorScheme.fromSeed(
      seedColor: brand,
      brightness: brightness,
    ).copyWith(
      surface: surface,
      onSurface: dark ? const Color(0xfff2f4f8) : const Color(0xff172030),
      onSurfaceVariant: dark
          ? const Color(0xffb0b6c3)
          : const Color(0xff576173),
      outline: dark ? const Color(0xff9ca5b5) : const Color(0xff636e80),
      outlineVariant: dark ? const Color(0xff353740) : const Color(0xffe1e5eb),
      surfaceContainerLow: raised,
      surfaceContainer: raised,
      surfaceContainerHigh: raised,
      surfaceContainerHighest: raised,
      primary: accent,
      onPrimary: dark ? surface : Colors.white,
      primaryContainer: pale,
      onPrimaryContainer: accent,
      secondaryContainer: pale,
      onSecondaryContainer: accent,
    );
  }

  static Color backdrop(Brightness b) =>
      b == Brightness.dark ? const Color(0xff0f1216) : const Color(0xfff1f4f8);
  static Color outgoing(Brightness b) =>
      b == Brightness.light ? brand : const Color(0xff214f9d);
  static Color incomingBubble(Brightness b) =>
      b == Brightness.light ? Colors.white : _darkRaised;

  /// Çevrimiçi ve "yazıyor" vurgusu.
  static const online = Color(0xFF22B573);

  /// Grup sohbetinde gönderen adlarının renkleri (addan sabit seçilir).
  static const senderColors = [
    Color(0xFF1E88E5),
    Color(0xFF43A047),
    Color(0xFFE53935),
    Color(0xFF8E24AA),
    Color(0xFFF4511E),
    Color(0xFF00897B),
    Color(0xFFD81B60),
    Color(0xFF3949AB),
  ];

  static Color senderColor(String name, Brightness brightness) {
    final base = senderColors[name.hashCode.abs() % senderColors.length];
    // Koyu temada okunabilsin diye açılır.
    return brightness == Brightness.dark
        ? Color.lerp(base, Colors.white, 0.35)!
        : base;
  }

  static ThemeData _build(ColorScheme scheme) {
    final base = ThemeData(
      colorScheme: scheme,
      useMaterial3: true,
      fontFamily: 'Roboto',
    );
    final text = base.textTheme.apply(
      bodyColor: scheme.onSurface,
      displayColor: scheme.onSurface,
    );
    return base.copyWith(
      scaffoldBackgroundColor: scheme.surface,
      textTheme: text.copyWith(
        headlineSmall: text.headlineSmall!.copyWith(
          fontSize: 29,
          fontWeight: FontWeight.w600,
          letterSpacing: -.6,
        ),
        titleLarge: text.titleLarge!.copyWith(fontWeight: FontWeight.w600),
        titleMedium: text.titleMedium!.copyWith(
          fontSize: 16,
          fontWeight: FontWeight.w500,
          letterSpacing: 0,
        ),
        bodyLarge: text.bodyLarge!.copyWith(
          fontSize: 16,
          fontWeight: FontWeight.w400,
          letterSpacing: 0,
          height: 1.35,
        ),
        bodyMedium: text.bodyMedium!.copyWith(fontSize: 14.5, letterSpacing: 0),
        labelMedium: text.labelMedium!.copyWith(
          fontSize: 12.5,
          fontWeight: FontWeight.w400,
          letterSpacing: 0,
          fontFeatures: [FontFeature.tabularFigures()],
        ),
        labelSmall: text.labelSmall!.copyWith(
          fontSize: 11.5,
          fontWeight: FontWeight.w400,
          letterSpacing: 0,
          fontFeatures: [FontFeature.tabularFigures()],
        ),
      ),
      appBarTheme: AppBarTheme(
        centerTitle: false,
        titleSpacing: 20,
        backgroundColor: scheme.surface,
        surfaceTintColor: Colors.transparent,
        actionsIconTheme: IconThemeData(
          size: 23,
          color: scheme.onSurfaceVariant,
        ),
        titleTextStyle: text.titleLarge!.copyWith(fontWeight: FontWeight.w600),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: scheme.surface,
        indicatorColor: Colors.transparent,
        height: 64,
        iconTheme: WidgetStateProperty.resolveWith(
          (states) => IconThemeData(
            size: 23,
            color: states.contains(WidgetState.selected)
                ? scheme.primary
                : scheme.onSurfaceVariant,
          ),
        ),
        labelTextStyle: WidgetStateProperty.resolveWith(
          (states) => text.labelMedium!.copyWith(
            fontSize: 12,
            letterSpacing: 0,
            color: states.contains(WidgetState.selected)
                ? scheme.primary
                : scheme.onSurfaceVariant,
            fontWeight: states.contains(WidgetState.selected)
                ? FontWeight.w600
                : FontWeight.w400,
          ),
        ),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: scheme.surfaceContainerLow,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      ),
      chipTheme: ChipThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        selectedColor: scheme.primaryContainer,
        backgroundColor: scheme.surface,
        labelStyle: text.labelLarge!.copyWith(
          color: scheme.onSurfaceVariant,
          letterSpacing: 0,
        ),
        secondaryLabelStyle: text.labelLarge!.copyWith(
          color: scheme.primary,
          fontWeight: FontWeight.w600,
          letterSpacing: 0,
        ),
        side: BorderSide.none,
        showCheckmark: false,
      ),
      listTileTheme: const ListTileThemeData(
        contentPadding: EdgeInsets.symmetric(horizontal: 16),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 48),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 48),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        showDragHandle: true,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
      ),
      dialogTheme: DialogThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      ),
    );
  }
}
