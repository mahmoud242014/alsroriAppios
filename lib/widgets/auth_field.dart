import 'package:flutter/material.dart';

/// The field every sign-in and sign-up box uses.
///
/// The default underline border drew a full-width rule under the last field, which read as a
/// divider between the field and the link below it rather than as part of the box. A filled,
/// outlined field carries its own edge, so nothing between the fields looks like a separator.
InputDecoration authFieldDecoration(String label, {Widget? suffixIcon}) => InputDecoration(
      labelText: label,
      filled: true,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
      suffixIcon: suffixIcon,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(width: 1.4),
      ),
    );

/// The same field for the forms that build their own `InputDecoration`: a theme the sign-in and
/// sign-up screens wrap their form in, so every box in them looks alike without editing each one.
InputDecorationTheme authInputDecorationTheme() => InputDecorationTheme(
      filled: true,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(width: 1.4),
      ),
    );
