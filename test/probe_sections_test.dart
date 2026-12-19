@Tags(['live'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/utilities/functions.dart' show sendAPIRequest;

/// Which route serves the site's events and games lists. Read-only GETs, one line each.
void main() {
  final cookie = Platform.environment['ALR_COOKIE'] ?? '';

  setUpAll(() async {
    HttpOverrides.global = null;
    SharedPreferences.setMockInitialValues({'x-lang': 'ar'});
  });

  testWidgets('probe', (t) async {
    if (cookie.isEmpty) {
      // ignore: avoid_print
      print('skipped: needs ALR_COOKIE');
      return;
    }
    final tries = <(String, Map<String, String>)>[
      ('feed/games', {'limit': '1'}),
      ('feed/search', {'q': 'ا', 'tab': 'events', 'offset': '0'}),
    ];
    for (final (path, q) in tries) {
      try {
        final r = await t.runAsync(() => sendAPIRequest(path,
            queryParameters: q, headers: {'Cookie': cookie}));
        final body = r == null ? '' : '${r['body']}';
        // ignore: avoid_print
        print('PROBE $path $q -> ${r?['statusCode']} ${body.length > 1600 ? body.substring(0, 1600) : body}');
      } catch (e) {
        // ignore: avoid_print
        print('PROBE $path $q -> threw $e');
      }
    }
  });
}
