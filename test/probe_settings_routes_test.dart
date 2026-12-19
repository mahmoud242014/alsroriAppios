@Tags(['live'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/utilities/functions.dart' show sendAPIRequest;

/// Which settings routes the site actually answers.
void main() {
  final cookie = Platform.environment['ALR_COOKIE'] ?? '';
  setUpAll(() async {
    HttpOverrides.global = null;
    SharedPreferences.setMockInitialValues({'x-lang': 'ar'});
  });
  testWidgets('settings routes', (t) async {
    if (cookie.isEmpty) return;
    final r = await t.runAsync(() => sendAPIRequest('feed/settings', headers: {'Cookie': cookie}));
    File('/downloads/site_settings_live.json')
        .writeAsStringSync(const JsonEncoder.withIndent('  ').convert(r?['body']));
    final d = r?['body']?['data'] as Map?;
    // ignore: avoid_print
    print('KEYS ${d?.keys.toList()}');
    // ignore: avoid_print
    print('PRIVACY ${jsonEncode(d?['privacy'])}');
    // ignore: avoid_print
    print('TOGGLES ${jsonEncode(d?['privacy_toggles'])}');
    // ignore: avoid_print
    print('NOTIF ${jsonEncode(d?['notifications'])}');
    // ignore: avoid_print
    print('WORDS ${jsonEncode(d?['words']).length > 300 ? jsonEncode(d?['words']).substring(0, 300) : jsonEncode(d?['words'])}');
  });
}
