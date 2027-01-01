import 'package:flutter/material.dart';

/// The app's colors. Each one has a single job: [accent] marks what can be tapped,
/// [gain] and [loss] only ever mean direction, [caution] is a warning, and [model]
/// names the AI model that wrote an analysis.
@immutable
class AppColors extends ThemeExtension<AppColors> {
  final Color paper;
  final Color raised;
  final Color wash;
  final Color rule;
  final Color outline;
  final Color ink;
  final Color muted;
  final Color accent;
  final Color onAccent;
  final Color accentWash;
  final Color gain;
  final Color loss;
  final Color caution;
  final Color cautionWash;

  const AppColors({
    required this.paper,
    required this.raised,
    required this.wash,
    required this.rule,
    required this.outline,
    required this.ink,
    required this.muted,
    required this.accent,
    required this.onAccent,
    required this.accentWash,
    required this.gain,
    required this.loss,
    required this.caution,
    required this.cautionWash,
  });

  Color get model => caution;

  static const light = AppColors(
    paper: Color(0xFFFFFFFF),
    raised: Color(0xFFFFFFFF),
    wash: Color(0xFFF2F4F3),
    rule: Color(0xFFDFE3E1),
    outline: Color(0xFF868E8A),
    ink: Color(0xFF141816),
    muted: Color(0xFF59625E),
    accent: Color(0xFF2638C4),
    onAccent: Color(0xFFFFFFFF),
    accentWash: Color(0xFFE9EBFB),
    gain: Color(0xFF08734A),
    loss: Color(0xFFBF2A1E),
    caution: Color(0xFF7D5200),
    cautionWash: Color(0xFFFDF1D3),
  );

  static const dark = AppColors(
    paper: Color(0xFF101312),
    raised: Color(0xFF1A1E1C),
    wash: Color(0xFF1E2321),
    rule: Color(0xFF2D3330),
    outline: Color(0xFF7C8580),
    ink: Color(0xFFEDF0EE),
    muted: Color(0xFFA5AEA9),
    accent: Color(0xFFA9B4FF),
    onAccent: Color(0xFF10184F),
    accentWash: Color(0xFF262C52),
    gain: Color(0xFF55C894),
    loss: Color(0xFFFF8D7E),
    caution: Color(0xFFEBC06A),
    cautionWash: Color(0xFF362B12),
  );

  /// Green above zero, red below it, plain at zero or without a value.
  Color direction(num? value) => value == null || value == 0 ? muted : (value > 0 ? gain : loss);

  @override
  AppColors copyWith() => this;

  @override
  AppColors lerp(AppColors? other, double t) => other == null || t < 0.5 ? this : other;
}

extension AppTheme on BuildContext {
  AppColors get colors => Theme.of(this).extension<AppColors>() ?? AppColors.light;
  TextTheme get text => Theme.of(this).textTheme;
}

/// The left and right edge every screen lines up on.
const pageMargin = 20.0;

ThemeData buildTheme(Brightness brightness) {
  final c = brightness == Brightness.light ? AppColors.light : AppColors.dark;

  TextStyle style(double size, FontWeight weight, double height, {Color? color, double spacing = 0}) => TextStyle(
        fontFamily: 'LibreFranklin',
        fontSize: size,
        fontWeight: weight,
        height: height,
        letterSpacing: spacing,
        color: color ?? c.ink,
      );

  const regular = FontWeight.w400;
  const medium = FontWeight.w500;
  const bold = FontWeight.w700;

  final text = TextTheme(
    displaySmall: style(38, bold, 1.1, spacing: -0.8),
    headlineMedium: style(26, bold, 1.2, spacing: -0.4),
    titleLarge: style(20, bold, 1.25, spacing: -0.2),
    titleMedium: style(17, bold, 1.3, spacing: -0.1),
    titleSmall: style(15, bold, 1.3),
    bodyLarge: style(16, regular, 1.55),
    bodyMedium: style(15, regular, 1.45),
    bodySmall: style(13, regular, 1.45, color: c.muted),
    labelLarge: style(15, bold, 1.25),
    labelMedium: style(13, medium, 1.35),
    labelSmall: style(12, medium, 1.35, color: c.muted),
  );

  const control = RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(8)));
  OutlineInputBorder field(Color color, [double width = 1]) => OutlineInputBorder(
        borderRadius: const BorderRadius.all(Radius.circular(8)),
        borderSide: BorderSide(color: color, width: width),
      );

  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    // A desktop browser would get tighter controls than a phone.
    visualDensity: VisualDensity.standard,
    materialTapTargetSize: MaterialTapTargetSize.padded,
    fontFamily: 'LibreFranklin',
    textTheme: text,
    extensions: [c],
    colorScheme: ColorScheme(
      brightness: brightness,
      primary: c.accent,
      onPrimary: c.onAccent,
      primaryContainer: c.accentWash,
      onPrimaryContainer: c.accent,
      secondary: c.accent,
      onSecondary: c.onAccent,
      secondaryContainer: c.accentWash,
      onSecondaryContainer: c.accent,
      error: c.loss,
      onError: c.paper,
      surface: c.paper,
      onSurface: c.ink,
      onSurfaceVariant: c.muted,
      surfaceContainerLowest: c.paper,
      surfaceContainerLow: c.raised,
      surfaceContainer: c.raised,
      surfaceContainerHigh: c.raised,
      surfaceContainerHighest: c.wash,
      outline: c.outline,
      outlineVariant: c.rule,
      inverseSurface: c.ink,
      onInverseSurface: c.paper,
      inversePrimary: brightness == Brightness.light ? AppColors.dark.accent : AppColors.light.accent,
    ),
    scaffoldBackgroundColor: c.paper,
    splashFactory: InkSparkle.splashFactory,
    appBarTheme: AppBarTheme(
      backgroundColor: c.paper,
      foregroundColor: c.ink,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleSpacing: pageMargin,
      titleTextStyle: text.titleLarge,
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: c.paper,
      surfaceTintColor: Colors.transparent,
      indicatorColor: c.accentWash,
      elevation: 0,
      height: 68,
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? text.labelSmall!.copyWith(color: c.accent, fontWeight: bold)
            : text.labelSmall!,
      ),
      iconTheme: WidgetStateProperty.resolveWith(
        (states) => IconThemeData(size: 24, color: states.contains(WidgetState.selected) ? c.accent : c.muted),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        textStyle: text.labelLarge,
        shape: control,
        minimumSize: const Size(64, 50),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: c.accent,
        textStyle: text.labelLarge,
        shape: control,
        side: BorderSide(color: c.outline),
        minimumSize: const Size(64, 48),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: c.accent,
        textStyle: text.labelLarge,
        shape: control,
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(horizontal: 12),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 15),
      border: field(c.outline),
      enabledBorder: field(c.outline),
      focusedBorder: field(c.accent, 2),
      errorBorder: field(c.loss),
      focusedErrorBorder: field(c.loss, 2),
      labelStyle: text.bodyMedium!.copyWith(color: c.muted),
      hintStyle: text.bodyMedium!.copyWith(color: c.muted),
      helperStyle: text.bodySmall,
      errorStyle: text.bodySmall!.copyWith(color: c.loss),
      suffixIconColor: c.muted,
      prefixIconColor: c.muted,
      errorMaxLines: 3,
      helperMaxLines: 3,
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: c.raised,
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
      dragHandleColor: c.outline,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: c.raised,
      surfaceTintColor: Colors.transparent,
      titleTextStyle: text.titleLarge,
      contentTextStyle: text.bodyMedium!.copyWith(color: c.muted),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(12))),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: c.ink,
      contentTextStyle: text.bodyMedium!.copyWith(color: c.paper),
      shape: control,
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: c.raised,
      surfaceTintColor: Colors.transparent,
      textStyle: text.bodyMedium,
      shape: control,
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        shape: const WidgetStatePropertyAll(control),
        minimumSize: const WidgetStatePropertyAll(Size(0, 46)),
        padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 8, vertical: 10)),
        side: WidgetStatePropertyAll(BorderSide(color: c.outline)),
        textStyle: WidgetStatePropertyAll(text.labelMedium),
        foregroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected) ? c.accent : c.ink,
        ),
        backgroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected) ? c.accentWash : Colors.transparent,
        ),
      ),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected) ? c.onAccent : c.outline,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected) ? c.accent : c.wash,
      ),
      trackOutlineColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected) ? c.accent : c.outline,
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: c.paper,
      selectedColor: c.accentWash,
      checkmarkColor: c.accent,
      side: BorderSide(color: c.outline),
      shape: control,
      labelStyle: text.labelMedium,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
    ),
    dividerTheme: DividerThemeData(color: c.rule, space: 1, thickness: 1),
    progressIndicatorTheme: ProgressIndicatorThemeData(color: c.accent),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(color: c.ink, borderRadius: const BorderRadius.all(Radius.circular(8))),
      textStyle: text.bodySmall!.copyWith(color: c.paper),
      padding: const EdgeInsets.all(12),
    ),
  );
}
