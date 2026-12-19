@Tags(['live'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/utilities/functions.dart' show sendAPIRequest;

/// Every settings route the app calls, as the site answers a GET on it today.
void main() {
  final cookie = Platform.environment['ALR_COOKIE'] ?? '';
  setUpAll(() async {
    HttpOverrides.global = null;
    SharedPreferences.setMockInitialValues({'x-lang': 'ar'});
  });
  testWidgets('settings routes get', (t) async {
    if (cookie.isEmpty) return;
    const paths = [
      'feed/settings/account',
      'feed/settings/sessions',
      'feed/settings/verification',
      'feed/invitations',
    ];
    for (final p in paths) {
      final r = await t.runAsync(() => sendAPIRequest(p, headers: {'Cookie': cookie}));
      final b = jsonEncode(r?['body']);
      // ignore: avoid_print
      print('GET $p -> ${r?['statusCode']} ${b.length > 260 ? b.substring(0, 260) : b}');
    }
  });
}
