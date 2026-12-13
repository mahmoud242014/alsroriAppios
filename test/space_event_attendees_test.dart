import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:network_image_mock/network_image_mock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:alsrori_app/screens/feed/space_screen.dart';

class _Disk extends AssetLoader {
  const _Disk();
  @override
  Future<Map<String, dynamic>?> load(String path, Locale locale) async => Map<String, dynamic>.from(
      jsonDecode(await File('$path/${locale.languageCode}-${locale.countryCode}.json').readAsString()) as Map);
}

Map<String, dynamic> ok(Map d) => {'statusCode': 200, 'body': {'status': 'success', 'data': d}};

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    TestWidgetsFlutterBinding.ensureInitialized();
    await EasyLocalization.ensureInitialized();
  });
  tearDown(() => debugSpaceLoader = null);

  Future<void> open(WidgetTester t, Map<String, dynamic> info) async {
    debugSpaceLoader = (type, id) async => ok({'info': info, 'locked': false, 'posts': const []});
    t.view.physicalSize = const Size(1080, 2200);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await mockNetworkImagesFor(() async {
      await t.pumpWidget(ProviderScope(
        child: EasyLocalization(
          supportedLocales: const [Locale('en', 'US')],
          path: 'assets/translations',
          assetLoader: const _Disk(),
          fallbackLocale: const Locale('en', 'US'),
          startLocale: const Locale('en', 'US'),
          child: Builder(
              builder: (context) => MaterialApp(
                  locale: context.locale,
                  supportedLocales: context.supportedLocales,
                  localizationsDelegates: context.localizationDelegates,
                  home: const SpaceScreen(type: 'event', id: '9'))),
        ),
      ));
      for (var i = 0; i < 40 && find.text('Concert').evaluate().isEmpty; i++) {
        await t.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
        await t.pump(const Duration(milliseconds: 100));
      }
    });
  }

  Map<String, dynamic> base({Object? attendees}) => {
        'id': 9,
        'title': 'Concert',
        'description': 'Live music',
        'picture': '',
        'cover': '',
        'start': '2026-12-20 20:00',
        'location': 'Cairo',
        'count': 12,
        'interested': 40,
        if (attendees != null) 'attendees': attendees,
      };

  testWidgets('with an attendees list the event shows them natively and offers no site page', (t) async {
    await open(t, base(attendees: [
      {'name': 'Sara', 'picture': ''},
      {'name': 'Ali', 'picture': ''},
      {'name': 'Nour', 'picture': ''},
    ]));
    expect(find.byKey(const Key('space_event_attendees_native')), findsOneWidget);
    expect(find.byKey(const Key('space_event_attendees')), findsNothing);
    expect(find.text('Attendees'), findsOneWidget);
  });

  testWidgets('no attendees field at all still draws natively and sends nobody to the site', (t) async {
    await open(t, base());
    expect(find.byKey(const Key('space_event_attendees_native')), findsOneWidget);
    expect(find.byKey(const Key('space_event_attendees_empty')), findsOneWidget);
    expect(find.byKey(const Key('space_event_attendees')), findsNothing);
  });

  testWidgets('an empty attendees list says nobody is going, natively', (t) async {
    await open(t, base(attendees: const []));
    expect(find.byKey(const Key('space_event_attendees_native')), findsOneWidget);
    expect(find.byKey(const Key('space_event_attendees_empty')), findsOneWidget);
    expect(find.text('Nobody is going yet.'), findsOneWidget);
    expect(find.byKey(const Key('space_event_attendees')), findsNothing);
  });
}
