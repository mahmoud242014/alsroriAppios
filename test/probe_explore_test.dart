@Tags(['live'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/utilities/functions.dart' show sendAPIRequest;

/// Whether the feed route carries the site's own filters for the Explore sections.
void main() {
  final cookie = Platform.environment['ALR_COOKIE'] ?? '';

  setUpAll(() async {
    HttpOverrides.global = null;
    SharedPreferences.setMockInitialValues({'x-lang': 'ar'});
  });

  testWidgets('explore probes', (t) async {
    if (cookie.isEmpty) return;
    Future<void> get(String path, Map<String, String> q) async {
      final r = await t.runAsync(() =>
          sendAPIRequest(path, queryParameters: q, headers: {'Cookie': cookie}));
      final b = '${r?['body']}';
      // ignore: avoid_print
      print('GET $path $q -> ${r?['statusCode']} ${b.length > 300 ? b.substring(0, 300) : b}');
    }

    for (final f in const ['poll', 'wallet', 'article', 'product']) {
      await get('feed/posts', {'filter': f, 'limit': '1'});
    }
  });
}
