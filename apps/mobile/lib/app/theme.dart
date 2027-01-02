import 'package:flutter/material.dart';

/// SebatPM brand theme (T-030): deep emerald, with plain surface app bars so the
/// brand color is kept for actions, selection and unread badges.
abstract final class AppTheme {
  /// The brand emerald; `fidelity` keeps primary close to this exact shade.
  static const brand = Color(0xFF0F766E);

  /// Corner radius shared by text fields.
  static const fieldRadius = 12.0;

  static ThemeData get light => _build(Brightness.light);

  static ThemeData get dark => _build(Brightness.dark);

  static ThemeData _build(Brightness brightness) {
    final scheme = ColorScheme.fromSeed(
      seedColor: brand,
      brightness: brightness,
      dynamicSchemeVariant: DynamicSchemeVariant.fidelity,
    );
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      appBarTheme: AppBarTheme(
        backgroundColor: scheme.surface,
        foregroundColor: scheme.onSurface,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        centerTitle: true,
      ),
      inputDecorationTheme: fieldDecoration(scheme),
    );
  }

  /// Soft filled fields with no resting outline and a thin brand edge on
  /// focus. The chat composer rounds the same borders into a pill.
  static InputDecorationThemeData fieldDecoration(ColorScheme scheme) {
    const radius = fieldRadius;
    OutlineInputBorder edge(Color color, [double width = 0]) =>
        OutlineInputBorder(
          borderRadius: BorderRadius.circular(radius),
          borderSide: width == 0
              ? BorderSide.none
              : BorderSide(color: color, width: width),
        );
    return InputDecorationThemeData(
      filled: true,
      fillColor: scheme.surfaceContainerHighest.withValues(alpha: 0.6),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      hintStyle: TextStyle(color: scheme.onSurfaceVariant),
      border: edge(scheme.outline),
      enabledBorder: edge(scheme.outline),
      disabledBorder: edge(scheme.outline),
      focusedBorder: edge(scheme.primary, 1.5),
      errorBorder: edge(scheme.error, 1),
      focusedErrorBorder: edge(scheme.error, 1.5),
    );
  }
}
