@Tags(['live'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/utilities/functions.dart' show sendAPIRequest;

/// What the site's account route accepts. The one POST sends the account's own current values, so
/// it changes nothing; it only shows which fields the route reads and what it answers.
void main() {
  final cookie = Platform.environment['ALR_COOKIE'] ?? '';

  setUpAll(() async {
    HttpOverrides.global = null;
    SharedPreferences.setMockInitialValues({'x-lang': 'ar'});
  });

  testWidgets('account probes', (t) async {
    if (cookie.isEmpty) return;
    Future<void> get(String path, [Map<String, String> q = const {}]) async {
      final r = await t.runAsync(() =>
          sendAPIRequest(path, queryParameters: q, headers: {'Cookie': cookie}));
      final b = '${r?['body']}';
      // ignore: avoid_print
      print('GET $path -> ${r?['statusCode']} ${b.length > 400 ? b.substring(0, 400) : b}');
    }

    await get('feed/settings/account');
    await get('events/list', {'view': 'discover', 'page': '1'});
    await get('events/list', {'view': 'category', 'category_id': '14', 'page': '1'});
    await get('events/list', {'view': 'discover', 'type': 'online', 'page': '1'});
    await get('events/list', {'view': 'discover', 'type': 'in_person', 'page': '1'});
    await get('events/get', {'event_id': '2'});
    final r = await t.runAsync(() => sendAPIRequest('feed/settings/account',
        method: 'POST',
        body: {'firstname': 'Play', 'lastname': 'Review', 'username': 'playreview'},
        headers: {'Cookie': cookie}));
    final b = '${r?['body']}';
    // ignore: avoid_print
    print('POST feed/settings/account (same values) -> ${r?['statusCode']} ${b.length > 500 ? b.substring(0, 500) : b}');
  });
}
