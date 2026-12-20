@Tags(['live'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/utilities/functions.dart' show sendAPIRequest;

void main() {
  final cookie = Platform.environment['ALR_COOKIE'] ?? '';
  setUpAll(() async {
    HttpOverrides.global = null;
    SharedPreferences.setMockInitialValues({'x-lang': 'ar'});
  });
  testWidgets('menu routes', (t) async {
    if (cookie.isEmpty) return;
    const paths = ['feed/menu', 'menu', 'site/menu', 'feed/sidebar', 'feed/navigation', 'feed/drawer', 'feed/forums'];
    for (final p in paths) {
      final r = await t.runAsync(() => sendAPIRequest(p, headers: {'Cookie': cookie}));
      final b = jsonEncode(r?['body']);
      // ignore: avoid_print
      print('$p -> ${r?['statusCode']} ${b.length > 300 ? b.substring(0, 300) : b}');
    }
  });
}
