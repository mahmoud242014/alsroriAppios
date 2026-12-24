import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/screens/feed/event_write_screen.dart';
import 'package:alsrori_app/utilities/events_api.dart';

Widget _host(Widget child) => EasyLocalization(
      supportedLocales: const [Locale('en', 'US')],
      path: 'assets/translations',
      fallbackLocale: const Locale('en', 'US'),
      startLocale: const Locale('en', 'US'),
      child: MaterialApp(locale: const Locale('en', 'US'), home: child),
    );

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await EasyLocalization.ensureInitialized();
  });

  setUp(() {
    EventsApi.post = (path, body) async => {
          'statusCode': 200,
          'body': {
            'status': 'success',
            'data': {
              'event': {'event_id': '1'}
            }
          }
        };
  });

  testWidgets('a title with no dates says so and posts nothing', (t) async {
    var posted = 0;
    EventsApi.post = (path, body) async {
      posted++;
      return {'statusCode': 200, 'body': {'status': 'success', 'data': {}}};
    };
    await t.pumpWidget(_host(const EventWriteScreen()));
    await t.enterText(find.byKey(const ValueKey('event_title')), 'Launch');
    await t.tap(find.byKey(const ValueKey('event_save')));
    await t.pump();
    expect(posted, 0);
    expect(find.byKey(const ValueKey('event_error')), findsOneWidget);
  });

  testWidgets('the site\'s own refusal is shown as it sent it', (t) async {
    EventsApi.post = (path, body) async => {
          'statusCode': 409,
          'body': {'status': 'error', 'message': 'category is closed'}
        };
    await t.pumpWidget(_host(EventWriteScreen(
      existing: const {
        'event_id': '7',
        'title': 'Launch',
        'place': 'Cairo',
        'start_date': '2027-01-05 19:00',
        'end_date': '2027-01-05 20:00',
        'category_id': '1',
        'privacy': 'public',
      },
      categories: const [
        {'category_id': '1', 'category_name': 'Talks'}
      ],
    )));
    await t.tap(find.byKey(const ValueKey('event_save')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 50));
    expect(find.text('category is closed'), findsOneWidget);
  });
}
