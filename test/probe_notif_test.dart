@Tags(['live'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/utilities/functions.dart' show sendAPIRequest;

/// Whether the site's notification route accepts the collaborative-posts key. The POST sends the
/// value the account already has, so it changes nothing.
void main() {
  final cookie = Platform.environment['ALR_COOKIE'] ?? '';

  setUpAll(() async {
    HttpOverrides.global = null;
    SharedPreferences.setMockInitialValues({'x-lang': 'ar'});
  });

  testWidgets('notif probe', (t) async {
    if (cookie.isEmpty) return;
    final r = await t.runAsync(() => sendAPIRequest('feed/settings/notifications',
        method: 'POST',
        body: {'email_collaborative_posts': true},
        headers: {'Cookie': cookie}));
    final b = '${r?['body']}';
    // ignore: avoid_print
    print('POST feed/settings/notifications {email_collaborative_posts: true} -> ${r?['statusCode']} ${b.length > 600 ? b.substring(0, 600) : b}');
  });
}
