import 'package:material_ui/material_ui.dart';

import 'models.dart';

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

/// Aki theme accent: pink background overlay and blue moving-lyrics color.
const Color akiPink = Color(0xFFFF76A4);
const Color akiBlue = Color(0xFF40B3EC);

/// Photo shown behind the whole app when the Aki theme is selected.
const String akiBackgroundAsset = 'assets/aki/background.jpg';

/// The colors one theme uses. Dark is the original Sonora look; Aki keeps
/// dark readable surfaces but swaps the accent and lyrics highlight to the
/// Aki blue and shows the photo background (pink overlay applied in main).
class SonoraPalette extends ThemeExtension<SonoraPalette> {
  const SonoraPalette({
    required this.background,
    required this.surface,
    required this.surfaceAlt,
    required this.border,
    required this.accent,
    required this.secondaryAccent,
    required this.text,
    required this.muted,
    required this.danger,
    required this.success,
    required this.lyricHighlight,
    required this.showBackgroundImage,
    required this.gradient,
  });

  static const SonoraPalette dark = SonoraPalette(
    background: SonoraColors.background,
    surface: SonoraColors.surface,
    surfaceAlt: SonoraColors.surfaceAlt,
    border: SonoraColors.border,
    accent: SonoraColors.yellow,
    secondaryAccent: SonoraColors.orange,
    text: SonoraColors.text,
    muted: SonoraColors.muted,
    danger: SonoraColors.danger,
    success: SonoraColors.success,
    lyricHighlight: SonoraColors.yellow,
    showBackgroundImage: false,
    gradient: SonoraColors.accentGradient,
  );

  static const SonoraPalette aki = SonoraPalette(
    background: akiPink,
    surface: Color(0xD1261220),
    surfaceAlt: Color(0xD9361C2E),
    border: Color(0x66FFCFE0),
    accent: akiBlue,
    secondaryAccent: akiBlue,
    text: SonoraColors.text,
    muted: Color(0xFFE8C9D4),
    danger: SonoraColors.danger,
    success: SonoraColors.success,
    lyricHighlight: akiBlue,
    showBackgroundImage: true,
    gradient: LinearGradient(
      colors: <Color>[akiBlue, Color(0xFF8ED4F7)],
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
    ),
  );

  static SonoraPalette forMode(AppThemeMode mode) =>
      mode == AppThemeMode.aki ? aki : dark;

  static SonoraPalette of(BuildContext context) =>
      Theme.of(context).extension<SonoraPalette>() ?? dark;

  final Color background;
  final Color surface;
  final Color surfaceAlt;
  final Color border;
  final Color accent;
  final Color secondaryAccent;
  final Color text;
  final Color muted;
  final Color danger;
  final Color success;
  final Color lyricHighlight;
  final bool showBackgroundImage;
  final LinearGradient gradient;

  @override
  SonoraPalette copyWith({
    Color? background,
    Color? surface,
    Color? surfaceAlt,
    Color? border,
    Color? accent,
    Color? secondaryAccent,
    Color? text,
    Color? muted,
    Color? danger,
    Color? success,
    Color? lyricHighlight,
    bool? showBackgroundImage,
    LinearGradient? gradient,
  }) {
    return SonoraPalette(
      background: background ?? this.background,
      surface: surface ?? this.surface,
      surfaceAlt: surfaceAlt ?? this.surfaceAlt,
      border: border ?? this.border,
      accent: accent ?? this.accent,
      secondaryAccent: secondaryAccent ?? this.secondaryAccent,
      text: text ?? this.text,
      muted: muted ?? this.muted,
      danger: danger ?? this.danger,
      success: success ?? this.success,
      lyricHighlight: lyricHighlight ?? this.lyricHighlight,
      showBackgroundImage: showBackgroundImage ?? this.showBackgroundImage,
      gradient: gradient ?? this.gradient,
    );
  }

  @override
  SonoraPalette lerp(ThemeExtension<SonoraPalette>? other, double t) {
    if (other is! SonoraPalette) return this;
    Color mix(Color a, Color b) => Color.lerp(a, b, t) ?? a;
    return SonoraPalette(
      background: mix(background, other.background),
      surface: mix(surface, other.surface),
      surfaceAlt: mix(surfaceAlt, other.surfaceAlt),
      border: mix(border, other.border),
      accent: mix(accent, other.accent),
      secondaryAccent: mix(secondaryAccent, other.secondaryAccent),
      text: mix(text, other.text),
      muted: mix(muted, other.muted),
      danger: mix(danger, other.danger),
      success: mix(success, other.success),
      lyricHighlight: mix(lyricHighlight, other.lyricHighlight),
      showBackgroundImage: t < 0.5
          ? showBackgroundImage
          : other.showBackgroundImage,
      gradient: t < 0.5 ? gradient : other.gradient,
    );
  }
}

/// Convenience so widgets can read the active palette as `context.palette`.
extension SonoraPaletteContext on BuildContext {
  SonoraPalette get palette => SonoraPalette.of(this);
}

ThemeData buildSonoraTheme({SonoraPalette palette = SonoraPalette.dark}) {
  final scaffoldColor = palette.showBackgroundImage
      ? Colors.transparent
      : palette.background;
  final scheme = ColorScheme.dark(
    primary: palette.accent,
    onPrimary: SonoraColors.background,
    secondary: palette.secondaryAccent,
    onSecondary: SonoraColors.background,
    surface: palette.surface,
    onSurface: palette.text,
    error: palette.danger,
    onError: SonoraColors.background,
  );

  final base = ThemeData.dark(useMaterial3: true);

  return base.copyWith(
    extensions: <ThemeExtension<dynamic>>[palette],
    colorScheme: scheme,
    scaffoldBackgroundColor: scaffoldColor,
    canvasColor: palette.showBackgroundImage
        ? palette.surface
        : palette.background,
    dividerColor: palette.border,
    splashColor: palette.accent.withValues(alpha: 0.08),
    highlightColor: palette.accent.withValues(alpha: 0.05),
    textTheme: base.textTheme
        .apply(bodyColor: palette.text, displayColor: palette.text)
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
          bodySmall: TextStyle(color: palette.muted),
          labelSmall: TextStyle(color: palette.muted, letterSpacing: 0.6),
        ),
    appBarTheme: AppBarTheme(
      backgroundColor: scaffoldColor,
      foregroundColor: palette.text,
      elevation: 0,
      centerTitle: false,
      surfaceTintColor: Colors.transparent,
      titleTextStyle: TextStyle(
        color: palette.text,
        fontSize: 20,
        fontWeight: FontWeight.w700,
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: palette.surface,
      indicatorColor: palette.accent.withValues(alpha: 0.16),
      surfaceTintColor: Colors.transparent,
      height: 68,
      labelTextStyle: WidgetStateProperty.resolveWith((states) {
        final selected = states.contains(WidgetState.selected);
        return TextStyle(
          fontSize: 11,
          fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
          color: selected ? palette.accent : palette.muted,
        );
      }),
      iconTheme: WidgetStateProperty.resolveWith((states) {
        final selected = states.contains(WidgetState.selected);
        return IconThemeData(
          color: selected ? palette.accent : palette.muted,
          size: 24,
        );
      }),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: palette.surfaceAlt,
      hintStyle: TextStyle(color: palette.muted),
      prefixIconColor: palette.muted,
      suffixIconColor: palette.muted,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: palette.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: palette.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: palette.accent, width: 1.4),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: palette.danger),
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: palette.surfaceAlt,
      selectedColor: palette.accent.withValues(alpha: 0.18),
      disabledColor: palette.surfaceAlt.withValues(alpha: 0.5),
      side: BorderSide(color: palette.border),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      labelStyle: TextStyle(color: palette.text, fontWeight: FontWeight.w600),
      secondaryLabelStyle: TextStyle(
        color: palette.accent,
        fontWeight: FontWeight.w700,
      ),
      checkmarkColor: palette.accent,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: palette.accent,
        foregroundColor: SonoraColors.background,
        disabledBackgroundColor: palette.surfaceAlt,
        disabledForegroundColor: palette.muted,
        minimumSize: const Size(0, 50),
        textStyle: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: palette.text,
        side: BorderSide(color: palette.border),
        minimumSize: const Size(0, 46),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(foregroundColor: palette.accent),
    ),
    sliderTheme: SliderThemeData(
      activeTrackColor: palette.accent,
      inactiveTrackColor: palette.border,
      thumbColor: palette.accent,
      overlayColor: palette.accent.withValues(alpha: 0.2),
      trackHeight: 3,
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: palette.accent,
      linearTrackColor: palette.border,
      circularTrackColor: palette.border,
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: palette.surfaceAlt,
      contentTextStyle: TextStyle(color: palette.text),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      actionTextColor: palette.accent,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: palette.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
    ),
    iconTheme: IconThemeData(color: palette.text),
    listTileTheme: ListTileThemeData(
      iconColor: palette.muted,
      textColor: palette.text,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: palette.surfaceAlt,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
  );
}
