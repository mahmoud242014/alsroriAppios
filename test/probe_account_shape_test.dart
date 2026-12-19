@Tags(['live'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/utilities/functions.dart' show sendAPIRequest;

/// What the account settings screen reads, as the site answers it today.
void main() {
  final cookie = Platform.environment['ALR_COOKIE'] ?? '';
  setUpAll(() async {
    HttpOverrides.global = null;
    SharedPreferences.setMockInitialValues({'x-lang': 'ar'});
  });
  testWidgets('account shape', (t) async {
    if (cookie.isEmpty) return;
    final r = await t.runAsync(() =>
        sendAPIRequest('feed/settings/account', headers: {'Cookie': cookie}));
    // ignore: avoid_print
    print('ACCOUNT ${r?['statusCode']} ${jsonEncode(r?['body'])}');
  });
}
