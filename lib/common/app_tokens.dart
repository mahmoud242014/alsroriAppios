import 'package:flutter/material.dart';

import 'themes.dart';

/// The one place a screen reads a colour from.
///
/// Screens used to name colours themselves (`Colors.white`, `Colors.black`, a raw hex), which is
/// why the light theme broke: a white panel stayed white on a white page, and black text stayed
/// black on the dark one. A screen asks for a *role* here and gets whatever the current theme says
/// that role is. Nothing outside this file should name a colour for a surface, a text or a border.
@immutable
class AppTokens extends ThemeExtension<AppTokens> {
  /// The page itself, behind everything.
  final Color background;

  /// A card, a sheet, a tile: something that sits on [background].
  final Color surface;

  /// One step up from [surface]: a pressed row, a chip, a field.
  final Color surfaceHigh;

  /// Body text and headings.
  final Color textPrimary;

  /// Captions, handles, timestamps, hints.
  final Color textSecondary;

  /// Hairlines and outlines.
  final Color border;

  /// The brand colour, for a filled action.
  final Color brand;

  /// Text and icons drawn on [brand].
  final Color onBrand;

  /// Text and icons drawn over a photo or a video.
  final Color onMedia;

  /// The dim behind a sheet or a dialog.
  final Color scrim;

  /// A destructive action, and an error.
  final Color danger;

  const AppTokens({
    required this.background,
    required this.surface,
    required this.surfaceHigh,
    required this.textPrimary,
    required this.textSecondary,
    required this.border,
    required this.brand,
    required this.onBrand,
    required this.onMedia,
    required this.scrim,
    required this.danger,
  });

  /// The site's default: night mode.
  static const AppTokens dark = AppTokens(
    background: xBackgroundColorDark,
    surface: xSurfaceDark,
    surfaceHigh: xSurfaceHighDark,
    textPrimary: xTextColorDark,
    textSecondary: Color(0xFFB0B3B8),
    border: xBorderColorDark,
    brand: xPrimaryColor,
    onBrand: Color(0xFFFFFFFF),
    onMedia: Color(0xFFFFFFFF),
    scrim: Color(0x99000000),
    danger: Color(0xFFE5484D),
  );

  /// The light theme is not the dark one flipped: the secondary text is darker than a mid grey so
  /// it still clears 4.5:1 on a white card, and the surface steps *up* towards white instead of
  /// down towards black.
  static const AppTokens light = AppTokens(
    background: Color(0xFFF5F6F8),
    surface: Color(0xFFFFFFFF),
    surfaceHigh: Color(0xFFEDEFF3),
    textPrimary: Color(0xFF101215),
    textSecondary: Color(0xFF5B616B),
    border: Color(0xFFDCE0E6),
    brand: xPrimaryColor,
    onBrand: Color(0xFFFFFFFF),
    onMedia: Color(0xFFFFFFFF),
    scrim: Color(0x66000000),
    danger: Color(0xFFC62828),
  );

  static AppTokens of(BuildContext context) =>
      Theme.of(context).extension<AppTokens>() ??
      (Theme.of(context).brightness == Brightness.dark ? dark : light);

  @override
  AppTokens copyWith({
    Color? background,
    Color? surface,
    Color? surfaceHigh,
    Color? textPrimary,
    Color? textSecondary,
    Color? border,
    Color? brand,
    Color? onBrand,
    Color? onMedia,
    Color? scrim,
    Color? danger,
  }) =>
      AppTokens(
        background: background ?? this.background,
        surface: surface ?? this.surface,
        surfaceHigh: surfaceHigh ?? this.surfaceHigh,
        textPrimary: textPrimary ?? this.textPrimary,
        textSecondary: textSecondary ?? this.textSecondary,
        border: border ?? this.border,
        brand: brand ?? this.brand,
        onBrand: onBrand ?? this.onBrand,
        onMedia: onMedia ?? this.onMedia,
        scrim: scrim ?? this.scrim,
        danger: danger ?? this.danger,
      );

  @override
  AppTokens lerp(ThemeExtension<AppTokens>? other, double t) {
    if (other is! AppTokens) return this;
    return AppTokens(
      background: Color.lerp(background, other.background, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      surfaceHigh: Color.lerp(surfaceHigh, other.surfaceHigh, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      border: Color.lerp(border, other.border, t)!,
      brand: Color.lerp(brand, other.brand, t)!,
      onBrand: Color.lerp(onBrand, other.onBrand, t)!,
      onMedia: Color.lerp(onMedia, other.onMedia, t)!,
      scrim: Color.lerp(scrim, other.scrim, t)!,
      danger: Color.lerp(danger, other.danger, t)!,
    );
  }
}

/// `context.tokens.surface` at the call site, which is short enough to use everywhere.
extension AppTokensX on BuildContext {
  AppTokens get tokens => AppTokens.of(this);
}
