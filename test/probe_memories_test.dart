@Tags(['live'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/utilities/functions.dart' show sendAPIRequest;

/// The profile memories route, as the site answers it today.
void main() {
  final cookie = Platform.environment['ALR_COOKIE'] ?? '';
  setUpAll(() async {
    HttpOverrides.global = null;
    SharedPreferences.setMockInitialValues({'x-lang': 'ar'});
  });
  testWidgets('memories', (t) async {
    if (cookie.isEmpty) return;
    final r = await t.runAsync(() => sendAPIRequest('profile/memories',
        queryParameters: {'user_id': '194', 'page': '1'}, headers: {'Cookie': cookie}));
    File('/downloads/memories_live.json')
        .writeAsStringSync(const JsonEncoder.withIndent('  ').convert(r?['body']));
    // ignore: avoid_print
    print('MEM ${r?['statusCode']} ${jsonEncode(r?['body']).length > 700 ? jsonEncode(r?['body']).substring(0, 700) : jsonEncode(r?['body'])}');
  });
}
