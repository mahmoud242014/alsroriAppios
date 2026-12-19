import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Loads the app's own Arabic font into the test renderer.
///
/// Without this every glyph in a golden is a filled box, because the test environment has no real
/// font behind the text. That makes a golden blind exactly where Arabic matters, so any golden that
/// contains Arabic loads Tajawal first and uses it as the theme's font family.
Future<void> loadAppFonts() async {
  /* Tajawal is also registered as Roboto, the family the test renderer falls back to, so text that
     does not name a family draws real Arabic glyphs instead of boxes */
  for (final entry in {
    'Tajawal': ['assets/fonts/Tajawal/Tajawal-Regular.ttf', 'assets/fonts/Tajawal/Tajawal-Bold.ttf'],
    'Roboto': ['assets/fonts/Tajawal/Tajawal-Regular.ttf', 'assets/fonts/Tajawal/Tajawal-Bold.ttf'],
    'Poppins': ['assets/fonts/Poppins/Poppins-Regular.ttf', 'assets/fonts/Poppins/Poppins-Bold.ttf'],
  }.entries) {
    final loader = FontLoader(entry.key);
    for (final path in entry.value) {
      final bytes = File(path).readAsBytesSync();
      loader.addFont(Future.value(ByteData.view(bytes.buffer)));
    }
    await loader.load();
  }
}

/// Loads the icon font the app draws with, out of the Flutter SDK the test runs on.
///
/// The test renderer has no icon font either, so every Icon drew a filled box in a frame and a
/// reviewer could not tell a heart from a gift. The font ships with the SDK, not with the app.
Future<void> loadIconFont() async {
  var root = Platform.environment['FLUTTER_ROOT'];
  if (root == null || root.isEmpty) {
    /* <flutter>/bin/cache/dart-sdk/bin/dart, so the SDK root is four levels up */
    var dir = File(Platform.resolvedExecutable).parent;
    for (var i = 0; i < 4; i++) {
      dir = dir.parent;
    }
    root = dir.path;
  }
  final file = File('$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
  if (!file.existsSync()) return;
  final loader = FontLoader('MaterialIcons')
    ..addFont(Future.value(ByteData.view(file.readAsBytesSync().buffer)));
  await loader.load();
}

/// The theme a golden should use so Arabic draws in the app's own face.
ThemeData arabicTheme() => ThemeData(fontFamily: 'Tajawal');
