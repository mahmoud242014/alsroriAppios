@Tags(['live'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/utilities/functions.dart' show sendAPIRequest;

/// Which write route the settings take, and whether the change survives a reload.
void main() {
  final cookie = Platform.environment['ALR_COOKIE'] ?? '';
  setUpAll(() async {
    HttpOverrides.global = null;
    SharedPreferences.setMockInitialValues({'x-lang': 'ar'});
  });
  testWidgets('settings write', (t) async {
    if (cookie.isEmpty) return;
    Future<Map<String, dynamic>> get() async =>
        await t.runAsync(() => sendAPIRequest('feed/settings', headers: {'Cookie': cookie})) ?? {};
    Future<Map<String, dynamic>> post(String path, Map<String, dynamic> body) async =>
        await t.runAsync(() => sendAPIRequest(path, method: 'POST', body: body, headers: {'Cookie': cookie})) ?? {};

    final before = await get();
    final old = (before['body']?['data']?['privacy_toggles'] as Map?)?['user_newsletter_enabled'];
    // the value before any of my runs was false; pin the restore to it
    final original = false;
    final flip = !(old == true);
    // ignore: avoid_print
    print('OLD user_newsletter_enabled=$old');

    final r = await post('feed/settings/privacy', {'user_newsletter_enabled': flip});
    // ignore: avoid_print
    print('POST feed/settings/privacy -> ${r['statusCode']}');
    final back = await get();
    final now = (back['body']?['data']?['privacy_toggles'] as Map?)?['user_newsletter_enabled'];
    // ignore: avoid_print
    print('READ BACK user_newsletter_enabled=$now (wanted $flip)');

    final restore = await post('feed/settings/privacy', {'user_newsletter_enabled': original});
    final finalRead = await get();
    // ignore: avoid_print
    print('RESTORE -> ${restore['statusCode']} now=${(finalRead['body']?['data']?['privacy_toggles'] as Map?)?['user_newsletter_enabled']}');
  });
}
