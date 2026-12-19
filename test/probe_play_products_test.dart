@Tags(['live'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/utilities/functions.dart' show sendAPIRequest;

/// What the site calls its wallet packs, and whether the products route exists.
void main() {
  final cookie = Platform.environment['ALR_COOKIE'] ?? '';
  setUpAll(() async {
    HttpOverrides.global = null;
    SharedPreferences.setMockInitialValues({'x-lang': 'ar'});
  });
  testWidgets('play products', (t) async {
    if (cookie.isEmpty) return;
    for (final p in ['feed/wallet/play/products', 'feed/wallet']) {
      final r = await t.runAsync(() => sendAPIRequest(p, headers: {'Cookie': cookie}));
      final b = jsonEncode(r?['body']);
      // ignore: avoid_print
      print('GET $p -> ${r?['statusCode']} ${b.length > 1500 ? b.substring(0, 1500) : b}');
    }
  });
}
