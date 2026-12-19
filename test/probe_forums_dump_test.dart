@Tags(['live'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/utilities/functions.dart' show sendAPIRequest;

/// Dumps the live forums shapes in full, so the screens can be built from them.
void main() {
  final cookie = Platform.environment['ALR_COOKIE'] ?? '';

  setUpAll(() async {
    HttpOverrides.global = null;
    SharedPreferences.setMockInitialValues({'x-lang': 'ar'});
  });

  testWidgets('forums dump', (t) async {
    if (cookie.isEmpty) return;
    final out = <String, dynamic>{};
    final calls = <List<Object>>[
      ['list', 'forums/list', <String, String>{'page': '1'}],
      ['forum', 'forums/forum', <String, String>{'forum_id': '2', 'page': '1'}],
      ['thread', 'forums/thread', <String, String>{'thread_id': '2', 'page': '1'}],
      ['board3', 'forums/forum', <String, String>{'forum_id': '3', 'page': '1'}],
    ];
    for (final c in calls) {
      final path = c[1] as String;
      final q = c[2] as Map<String, String>;
      final r = await t.runAsync(() =>
          sendAPIRequest(path, queryParameters: q, headers: {'Cookie': cookie}));
      out[c[0] as String] = {'code': r?['statusCode'], 'body': r?['body']};
    }
    File('/downloads/forums_live.json').writeAsStringSync(const JsonEncoder.withIndent('  ').convert(out));
    // ignore: avoid_print
    print('WROTE ${File('/downloads/forums_live.json').lengthSync()}');
  });
}
