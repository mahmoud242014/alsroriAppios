@Tags(['live'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/utilities/functions.dart' show sendAPIRequest;

/// Read the privacy settings, change one toggle, read it back, then restore it.
void main() {
  final cookie = Platform.environment['ALR_COOKIE'] ?? '';
  setUpAll(() async {
    HttpOverrides.global = null;
    SharedPreferences.setMockInitialValues({'x-lang': 'ar'});
  });
  testWidgets('privacy round trip', (t) async {
    if (cookie.isEmpty) return;
    Future<Map<String, dynamic>> get() async =>
        await t.runAsync(() => sendAPIRequest('feed/settings/privacy', headers: {'Cookie': cookie})) ??
        {'statusCode': 0};
    Future<Map<String, dynamic>> post(Map<String, dynamic> body) async =>
        await t.runAsync(() => sendAPIRequest('feed/settings/privacy',
            method: 'POST', body: body, headers: {'Cookie': cookie})) ??
        {'statusCode': 0};

    final before = await get();
    // ignore: avoid_print
    print('BEFORE ${before['statusCode']} ${jsonEncode(before['body'])}');
    final data = before['body']?['data'] as Map?;
    final toggles = data?['privacy_toggles'] as Map?;
    if (toggles == null || toggles.isEmpty) {
      // ignore: avoid_print
      print('NO TOGGLES');
      return;
    }
    final key = toggles.keys.first as String;
    final old = toggles[key];
    final flipped = !(old == true || old == 1 || old == '1');
    final after = await post({key: flipped});
    // ignore: avoid_print
    print('POST $key=$flipped -> ${after['statusCode']} ${jsonEncode(after['body'])}');
    final back = await get();
    final now = (back['body']?['data']?['privacy_toggles'] as Map?)?[key];
    // ignore: avoid_print
    print('AFTER $key=$now (was $old)');
    final restored = await post({key: old});
    // ignore: avoid_print
    print('RESTORE $key=$old -> ${restored['statusCode']}');
    final finalRead = await get();
    // ignore: avoid_print
    print('FINAL $key=${(finalRead['body']?['data']?['privacy_toggles'] as Map?)?[key]}');
  });
}
