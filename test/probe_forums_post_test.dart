@Tags(['live'])
library;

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
  testWidgets('post a reply', (t) async {
    if (cookie.isEmpty) return;
    final r = await t.runAsync(() => sendAPIRequest('feed/forums/reply',
        method: 'POST',
        body: {'thread_id': '2', 'text': 'رد من التطبيق للتأكد من مسار الإرسال.'},
        headers: {'Cookie': cookie}));
    // ignore: avoid_print
    print('POST -> ${r?['statusCode']} ${r?['body']}');
  });
}
