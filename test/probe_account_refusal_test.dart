@Tags(['live'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/utilities/functions.dart' show sendAPIRequest;

/// The site's refusals for the two account routes, with values that change nothing: a wrong current
/// password is refused before anything is written.
void main() {
  final cookie = Platform.environment['ALR_COOKIE'] ?? '';

  setUpAll(() async {
    HttpOverrides.global = null;
    SharedPreferences.setMockInitialValues({'x-lang': 'ar'});
  });

  testWidgets('refusals', (t) async {
    if (cookie.isEmpty) return;
    Future<void> post(String path, Map<String, dynamic> body) async {
      final r = await t.runAsync(() => sendAPIRequest(path,
          method: 'POST', body: body, headers: {'Cookie': cookie}));
      // ignore: avoid_print
      print('POST $path -> ${r?['statusCode']} ${r?['body']}');
    }

    await post('feed/settings/password',
        {'current': 'not-the-password', 'new': 'x1y2z3', 'confirm': 'x1y2z3'});
    await post('feed/settings/password',
        {'current': 'not-the-password', 'new': 'x1y2z3', 'confirm': 'different'});
    await post('feed/settings/account', {
      'firstname': 'Play',
      'lastname': 'Review',
      'username': 'playreview',
      'password': 'not-the-password',
      'email': 'playreview@alsrori.com',
    });
  });
}
