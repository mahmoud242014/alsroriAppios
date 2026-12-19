@Tags(['live'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/utilities/functions.dart' show sendAPIRequest;

/// The notifications write route, read back from feed/settings, then restored.
void main() {
  final cookie = Platform.environment['ALR_COOKIE'] ?? '';
  setUpAll(() async {
    HttpOverrides.global = null;
    SharedPreferences.setMockInitialValues({'x-lang': 'ar'});
  });
  testWidgets('notifications write', (t) async {
    if (cookie.isEmpty) return;
    Future<Map<String, dynamic>> get() async =>
        await t.runAsync(() => sendAPIRequest('feed/settings', headers: {'Cookie': cookie})) ?? {};
    Future<Map<String, dynamic>> post(String path, Map<String, dynamic> body) async =>
        await t.runAsync(() => sendAPIRequest(path, method: 'POST', body: body, headers: {'Cookie': cookie})) ?? {};

    final before = await get();
    final old = (before['body']?['data']?['notifications'] as Map?)?['email_post_likes'];
    // ignore: avoid_print
    print('OLD email_post_likes=$old');
    final flip = !(old == true);
    final r = await post('feed/settings/notifications', {'email_post_likes': flip});
    // ignore: avoid_print
    print('POST feed/settings/notifications -> ${r['statusCode']} ${jsonEncode(r['body']).length > 160 ? jsonEncode(r['body']).substring(0, 160) : jsonEncode(r['body'])}');
    final back = await get();
    // ignore: avoid_print
    print('READ BACK email_post_likes=${(back['body']?['data']?['notifications'] as Map?)?['email_post_likes']} (wanted $flip)');
    final restore = await post('feed/settings/notifications', {'email_post_likes': old});
    final fin = await get();
    // ignore: avoid_print
    print('RESTORE -> ${restore['statusCode']} now=${(fin['body']?['data']?['notifications'] as Map?)?['email_post_likes']}');
  });
}
