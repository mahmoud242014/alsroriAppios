import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/screens/feed/feed_sections_screen.dart';

/// The scheduled page is the one section the site filters (`type=all|reel`), and the app sends the
/// filter the member picked. Nothing else carries a `type`.
void main() {
  final asked = <Map<String, dynamic>>[];

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await EasyLocalization.ensureInitialized();
  });

  setUp(() {
    asked.clear();
    debugSectionRequest = (endpoint, query) async {
      asked.add(Map<String, dynamic>.from(query));
      return {
        'statusCode': 200,
        'body': {
          'status': 'success',
          'data': {'posts': <dynamic>[], 'paging': {'page': 1, 'has_more': false}}
        }
      };
    };
  });

  Widget host(String section) => EasyLocalization(
        supportedLocales: const [Locale('en', 'US')],
        path: 'assets/translations',
        fallbackLocale: const Locale('en', 'US'),
        startLocale: const Locale('en', 'US'),
        child: MaterialApp(locale: const Locale('en', 'US'), home: FeedSectionScreen(section: section)),
      );

  testWidgets('scheduled asks with type=all, then type=reel when the filter is picked', (t) async {
    await t.pumpWidget(host('scheduled'));
    await t.pump();
    expect(asked.first['section'], 'scheduled');
    expect(asked.first['type'], 'all');

    await t.tap(find.byKey(const ValueKey('section_filter_reel')));
    await t.pump();
    expect(asked.last['type'], 'reel');
  });

  testWidgets('another section carries no type and no filter row', (t) async {
    await t.pumpWidget(host('saved'));
    await t.pump();
    expect(asked.first.containsKey('type'), isFalse);
    expect(find.byKey(const ValueKey('section_filter_reel')), findsNothing);
  });
}
