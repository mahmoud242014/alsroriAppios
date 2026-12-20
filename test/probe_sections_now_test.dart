@Tags(['live'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/utilities/functions.dart' show sendAPIRequest;

/// Which sections have content on the site right now.
void main() {
  final cookie = Platform.environment['ALR_COOKIE'] ?? '';
  setUpAll(() async {
    HttpOverrides.global = null;
    SharedPreferences.setMockInitialValues({'x-lang': 'ar'});
  });
  testWidgets('sections now', (t) async {
    if (cookie.isEmpty) return;
    const calls = <List<String>>[
      ['funding/list', '1'],
      ['feed/posts', '1'],
      ['forums/list', '1'],
      ['movies/list', '1'],
      ['events/list', '1'],
    ];
    for (final c in calls) {
      final r = await t.runAsync(() => sendAPIRequest(c[0],
          queryParameters: {'page': c[1]}, headers: {'Cookie': cookie}));
      final b = jsonEncode(r?['body']);
      // ignore: avoid_print
      print('${c[0]} -> ${r?['statusCode']} ${b.length > 240 ? b.substring(0, 240) : b}');
    }
  });
}
