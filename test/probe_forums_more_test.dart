@Tags(['live'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/utilities/functions.dart' show sendAPIRequest;

/// The two forums routes the app uses for my-threads and search, and the site's own forums search.
void main() {
  final cookie = Platform.environment['ALR_COOKIE'] ?? '';
  setUpAll(() async {
    HttpOverrides.global = null;
    SharedPreferences.setMockInitialValues({'x-lang': 'ar'});
  });
  testWidgets('forums more', (t) async {
    if (cookie.isEmpty) return;
    final calls = <List<Object>>[
      ['my-threads', 'feed/forums/my-threads', <String, String>{}],
      ['search-app', 'feed/forums/search', <String, String>{'q': 'ترحيب', 'type': 'threads', 'forum_id': 'all'}],
      ['search-site', 'forums/search', <String, String>{'q': 'ترحيب'}],
      ['list-now', 'forums/list', <String, String>{'page': '1'}],
    ];
    final out = <String, dynamic>{};
    for (final c in calls) {
      final r = await t.runAsync(() => sendAPIRequest(c[1] as String,
          queryParameters: c[2] as Map<String, String>, headers: {'Cookie': cookie}));
      out[c[0] as String] = {'code': r?['statusCode'], 'body': r?['body']};
    }
    File('/downloads/forums_more_live.json').writeAsStringSync(const JsonEncoder.withIndent('  ').convert(out));
    for (final k in out.keys) {
      // ignore: avoid_print
      final b = jsonEncode(out[k]['body']);
      print('$k -> ${out[k]['code']} ${b.length > 400 ? b.substring(0, 400) : b}');
    }
  });
}
