import 'dart:convert';
import 'dart:io';

import 'package:easy_localization/src/localization.dart' show Localization;
import 'package:easy_localization/src/translations.dart' show Translations;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:network_image_mock/network_image_mock.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/providers/feed_provider.dart';
import 'package:alsrori_app/screens/feed/profile_screen.dart';
import 'package:alsrori_app/utilities/profile_about.dart';
import 'package:alsrori_app/widgets/profile_details.dart';
import 'support/highlights_stub.dart';

/// The details block on the profile: one friends count, an Arabic section label, and a privacy
/// marker that reads as its own thing instead of running into the row's label.
void _load(Locale locale, String file) {
  final map =
      jsonDecode(File('assets/translations/$file').readAsStringSync()) as Map<String, dynamic>;
  Localization.load(locale, translations: Translations(map));
}

Widget _app(Widget child) =>
    MaterialApp(home: Scaffold(body: SingleChildScrollView(child: child)));

Map<String, dynamic> _about({bool visible = true}) => {
      'user_id': 9,
      'user_name': 'mahmoud',
      'user_fullname': 'Mahmoud Ali',
      'is_me': true,
      'visible': {
        'gender': visible,
        'birthday': visible,
        'relationship': visible,
        'work': visible,
        'education': visible,
        'location': visible,
        'website': visible,
        'social': visible,
      },
      'about': {
        'gender': {'id': 1, 'name': 'Male'},
        'birthday': {'date': '21 November', 'age': 27},
        'relationship': {'status': 'single', 'label': 'Single'},
        'work': {'title': 'Engineer', 'place': 'Alsrori', 'url': ''},
        'education': {'major': 'CS', 'school': 'Cairo University', 'class': ''},
        'location': {'city': 'Cairo', 'hometown': ''},
        'website': '',
        'social': {},
      },
      'counts': {'friends': 0, 'followers': 0, 'following': 0, 'posts': 0, 'mutual_friends': 0},
      'friends': [],
      'friends_has_more': 0,
    };

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    stubHighlights();
  });

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    _load(const Locale('en', 'US'), 'en-US.json');
  });

  testWidgets('the friends count is on the profile once, not above and below the details',
      (t) async {
    await mockNetworkImagesFor(() async {
      profileAboutApi = (path, {Map<String, String>? query}) async =>
          {'statusCode': 200, 'body': {'status': 'success', 'data': _about()}};
      t.view.physicalSize = const Size(900, 2600);
      t.view.devicePixelRatio = 1.0;
      addTearDown(t.view.reset);
      await t.pumpWidget(ProviderScope(
        overrides: [
          profileProvider.overrideWith((ref, u) async => {
                'profile': {
                  'user_id': 9,
                  'user_name': 'mahmoud',
                  'user_fullname': 'Mahmoud Ali',
                  'is_me': 1,
                  'friends_count': 0,
                  'user_cover': '',
                  'user_picture': '',
                },
                'posts': <dynamic>[],
                'has_more': false
              })
        ],
        child: const MaterialApp(home: ProfileScreen(username: 'mahmoud')),
      ));
      for (var i = 0; i < 20; i++) {
        await t.pump(const Duration(milliseconds: 50));
      }
      expect(find.byKey(const Key('profile_details')), findsOneWidget,
          reason: 'the about route answered, so the details block is on screen');
      expect(find.text('0 friends'), findsOneWidget,
          reason: 'the site shows its counters once, inside the details block');
    });
  });

  test('the catalog carries an Arabic label for the section', () {
    final ar = jsonDecode(File('assets/translations/ar-SA.json').readAsStringSync()) as Map;
    final en = jsonDecode(File('assets/translations/en-US.json').readAsStringSync()) as Map;
    expect(ar['Personal details'], 'التفاصيل الشخصية');
    expect(ar['Personal details'], isNot('Personal details'),
        reason: 'the raw key must not reach an Arabic screen');
    expect(en['Personal details'], 'Personal details');
    /* every label the details block asks for has an entry, so none can fall back to its key */
    for (final k in [
      'Personal details',
      'Work',
      'Education',
      'Location',
      'Links',
      'Contact info',
      'Private',
      'friends',
    ]) {
      expect(ar[k], isNotNull, reason: '$k has no Arabic entry');
    }
  });

  testWidgets('a hidden section separates its label from the privacy marker', (t) async {
    await mockNetworkImagesFor(() async {
      _load(const Locale('ar', 'SA'), 'ar-SA.json');
      profileAboutApi = (path, {Map<String, String>? query}) async =>
          {'statusCode': 200, 'body': {'status': 'success', 'data': _about(visible: false)}};
      final about = (await ProfileAboutClient().load(userId: 9)).about!;
      await t.pumpWidget(_app(ProfileDetails(about: about)));
      await t.pump();
      for (final k in ['gender', 'birthday', 'relationship', 'work', 'education', 'location', 'links', 'contact']) {
        final row = find.byKey(Key('about_row_$k'));
        expect(row, findsOneWidget, reason: 'the row is kept for $k');
        expect(find.descendant(of: row, matching: find.byIcon(Icons.lock_outline)),
            findsOneWidget,
            reason: 'the privacy state is its own mark on $k, not glued to the label');
        expect(t.widget<Text>(find.byKey(Key('about_value_$k'))).data, 'خاص');
      }
      /* the label no longer carries a trailing space that the value can run into */
      expect(find.byKey(const Key('about_section_personal')), findsOneWidget);
      expect(find.text('العمل: '), findsNothing);
      expect(find.text('العمل:'), findsOneWidget);
    });
  });
}
