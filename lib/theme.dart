import 'package:material_ui/material_ui.dart';

class SonoraColors {
  static const Color background = Color(0xFF0B0B0F);
  static const Color surface = Color(0xFF15151D);
  static const Color surfaceAlt = Color(0xFF1D1D28);
  static const Color border = Color(0xFF2A2A38);
  static const Color yellow = Color(0xFFFFC107);
  static const Color orange = Color(0xFFFF8A00);
  static const Color text = Color(0xFFF5F5F7);
  static const Color muted = Color(0xFF9B9BA8);
  static const Color danger = Color(0xFFFF5C5C);
  static const Color success = Color(0xFF3DDC97);

  static const LinearGradient accentGradient = LinearGradient(
    colors: <Color>[yellow, orange],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );
}

ThemeData buildSonoraTheme() {
  const scheme = ColorScheme.dark(
    primary: SonoraColors.yellow,
    onPrimary: SonoraColors.background,
    secondary: SonoraColors.orange,
    onSecondary: SonoraColors.background,
    surface: SonoraColors.surface,
    onSurface: SonoraColors.text,
    error: SonoraColors.danger,
    onError: SonoraColors.background,
  );

  final base = ThemeData.dark(useMaterial3: true);

  return base.copyWith(
    colorScheme: scheme,
    scaffoldBackgroundColor: SonoraColors.background,
    canvasColor: SonoraColors.background,
    dividerColor: SonoraColors.border,
    splashColor: SonoraColors.yellow.withValues(alpha: 0.08),
    highlightColor: SonoraColors.yellow.withValues(alpha: 0.05),
    textTheme: base.textTheme
        .apply(
          bodyColor: SonoraColors.text,
          displayColor: SonoraColors.text,
        )
        .copyWith(
          headlineMedium: const TextStyle(
            fontWeight: FontWeight.w800,
            letterSpacing: -0.8,
          ),
          headlineSmall: const TextStyle(
            fontWeight: FontWeight.w700,
            letterSpacing: -0.4,
          ),
          titleLarge: const TextStyle(fontWeight: FontWeight.w700),
          titleMedium: const TextStyle(fontWeight: FontWeight.w600),
          bodySmall: const TextStyle(color: SonoraColors.muted),
          labelSmall: const TextStyle(
            color: SonoraColors.muted,
            letterSpacing: 0.6,
          ),
        ),
    appBarTheme: const AppBarTheme(
      backgroundColor: SonoraColors.background,
      foregroundColor: SonoraColors.text,
      elevation: 0,
      centerTitle: false,
      surfaceTintColor: Colors.transparent,
      titleTextStyle: TextStyle(
        color: SonoraColors.text,
        fontSize: 20,
        fontWeight: FontWeight.w700,
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: SonoraColors.surface,
      indicatorColor: SonoraColors.yellow.withValues(alpha: 0.16),
      surfaceTintColor: Colors.transparent,
      height: 68,
      labelTextStyle: WidgetStateProperty.resolveWith((states) {
        final selected = states.contains(WidgetState.selected);
        return TextStyle(
          fontSize: 11,
          fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
          color: selected ? SonoraColors.yellow : SonoraColors.muted,
        );
      }),
      iconTheme: WidgetStateProperty.resolveWith((states) {
        final selected = states.contains(WidgetState.selected);
        return IconThemeData(
          color: selected ? SonoraColors.yellow : SonoraColors.muted,
          size: 24,
        );
      }),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: SonoraColors.surfaceAlt,
      hintStyle: const TextStyle(color: SonoraColors.muted),
      prefixIconColor: SonoraColors.muted,
      suffixIconColor: SonoraColors.muted,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: const BorderSide(color: SonoraColors.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: const BorderSide(color: SonoraColors.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: const BorderSide(color: SonoraColors.yellow, width: 1.4),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: const BorderSide(color: SonoraColors.danger),
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: SonoraColors.surfaceAlt,
      selectedColor: SonoraColors.yellow.withValues(alpha: 0.18),
      disabledColor: SonoraColors.surfaceAlt.withValues(alpha: 0.5),
      side: const BorderSide(color: SonoraColors.border),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      labelStyle: const TextStyle(
        color: SonoraColors.text,
        fontWeight: FontWeight.w600,
      ),
      secondaryLabelStyle: const TextStyle(
        color: SonoraColors.yellow,
        fontWeight: FontWeight.w700,
      ),
      checkmarkColor: SonoraColors.yellow,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: SonoraColors.yellow,
        foregroundColor: SonoraColors.background,
        disabledBackgroundColor: SonoraColors.surfaceAlt,
        disabledForegroundColor: SonoraColors.muted,
        minimumSize: const Size(0, 50),
        textStyle: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: SonoraColors.text,
        side: const BorderSide(color: SonoraColors.border),
        minimumSize: const Size(0, 46),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(foregroundColor: SonoraColors.yellow),
    ),
    sliderTheme: const SliderThemeData(
      activeTrackColor: SonoraColors.yellow,
      inactiveTrackColor: SonoraColors.border,
      thumbColor: SonoraColors.yellow,
      overlayColor: Color(0x33FFC107),
      trackHeight: 3,
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(
      color: SonoraColors.yellow,
      linearTrackColor: SonoraColors.border,
      circularTrackColor: SonoraColors.border,
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: SonoraColors.surfaceAlt,
      contentTextStyle: const TextStyle(color: SonoraColors.text),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      actionTextColor: SonoraColors.yellow,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: SonoraColors.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
    ),
    iconTheme: const IconThemeData(color: SonoraColors.text),
    listTileTheme: const ListTileThemeData(
      iconColor: SonoraColors.muted,
      textColor: SonoraColors.text,
      contentPadding: EdgeInsets.symmetric(horizontal: 16),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: SonoraColors.surfaceAlt,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
  );
}
