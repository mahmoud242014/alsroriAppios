import 'dart:convert';
import 'dart:io';

import 'package:easy_localization/src/localization.dart' show Localization;
import 'package:easy_localization/src/translations.dart' show Translations;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:network_image_mock/network_image_mock.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/utilities/profile_about.dart';
import 'package:alsrori_app/screens/feed/site_link_unavailable_screen.dart';
import 'package:alsrori_app/utilities/external_link.dart';
import 'package:alsrori_app/widgets/profile_details.dart';

/// Contact info and links on the profile open inside the app when the site stored a link,
/// and stay plain text when the value is only a handle.
void _load(Locale locale, String file) {
  final map =
      jsonDecode(File('assets/translations/$file').readAsStringSync()) as Map<String, dynamic>;
  Localization.load(locale, translations: Translations(map));
}

Map<String, dynamic> _about({String website = '', Map<String, String> social = const {}}) => {
      'user_id': 9,
      'user_name': 'mahmoud',
      'user_fullname': 'Mahmoud Ali',
      'is_me': true,
      'visible': {
        'gender': true,
        'birthday': true,
        'relationship': true,
        'work': true,
        'education': true,
        'location': true,
        'website': true,
        'social': true,
      },
      'about': {
        'gender': {'id': 1, 'name': 'Male'},
        'birthday': {'date': '21 November', 'age': 27},
        'relationship': {'status': 'single', 'label': 'Single'},
        'work': {'title': 'Engineer', 'place': 'Alsrori', 'url': ''},
        'education': {'major': 'CS', 'school': 'Cairo University', 'class': ''},
        'location': {'city': 'Cairo', 'hometown': ''},
        'website': website,
        'social': social,
      },
      'counts': {'friends': 0, 'followers': 0, 'following': 0, 'posts': 0, 'mutual_friends': 0},
      'friends': [],
      'friends_has_more': 0,
    };

Future<ProfileDetails> _details(Map<String, dynamic> data) async {
  profileAboutApi = (path, {Map<String, String>? query}) async =>
      {'statusCode': 200, 'body': {'status': 'success', 'data': data}};
  final about = (await ProfileAboutClient().load(userId: 9)).about!;
  return ProfileDetails(about: about);
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  setUp(() => externalLauncher = (uri) async => true);
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    _load(const Locale('en', 'US'), 'en-US.json');
  });

  testWidgets('somebody else\'s link leaves the app, after saying where it goes', (t) async {
    await mockNetworkImagesFor(() async {
      t.view.physicalSize = const Size(900, 2600);
      t.view.devicePixelRatio = 1.0;
      addTearDown(t.view.reset);
      final details = await _details(_about(website: 'example.com'));
      await t.pumpWidget(ProviderScope(
          child: MaterialApp(home: Scaffold(body: SingleChildScrollView(child: details)))));
      await t.pump();

      expect(find.byKey(const Key('about_row_links_tap')), findsOneWidget,
          reason: 'the row itself is the tap target');
      await t.tap(find.byKey(const Key('about_row_links_tap')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('external-link-dialog')), findsOneWidget,
          reason: 'the browser is deliberate, so the person is told first');
      expect(find.textContaining('This link leaves the app.'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('external-link-cancel')));
      await t.pumpAndSettle();
      await t.pumpWidget(const SizedBox());
    });
  });

  testWidgets('a link back to the site never opens a page of the site', (t) async {
    await mockNetworkImagesFor(() async {
      t.view.physicalSize = const Size(900, 2600);
      t.view.devicePixelRatio = 1.0;
      addTearDown(t.view.reset);
      final details = await _details(_about(website: 'alsrori.com/somewhere/new'));
      await t.pumpWidget(ProviderScope(
          child: MaterialApp(home: Scaffold(body: SingleChildScrollView(child: details)))));
      await t.pump();

      await t.tap(find.byKey(const Key('about_row_links_tap')));
      await t.pumpAndSettle();
      expect(find.byType(SiteLinkUnavailableScreen), findsOneWidget,
          reason: 'no browser, no web view: the app says it has no screen for it');
      expect(find.byKey(const ValueKey('site-link-address')), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    });
  });

  testWidgets('a contact that is a link opens, a handle stays plain text', (t) async {
    await mockNetworkImagesFor(() async {
      t.view.physicalSize = const Size(900, 2600);
      t.view.devicePixelRatio = 1.0;
      addTearDown(t.view.reset);
      final details = await _details(_about(social: {
        'facebook': 'https://facebook.com/alsrori',
        'telegram': 'alsrori_tg',
      }));
      await t.pumpWidget(ProviderScope(
          child: MaterialApp(home: Scaffold(body: SingleChildScrollView(child: details)))));
      await t.pump();

      expect(find.byKey(const Key('about_row_contact')), findsOneWidget);
      expect(find.byKey(const Key('about_contact_facebook')), findsOneWidget);
      expect(find.byKey(const Key('about_contact_telegram')), findsNothing,
          reason: 'a handle is not a link and must not pretend to be one');
      expect(find.text('telegram: alsrori_tg'), findsOneWidget);

      await t.tap(find.byKey(const Key('about_contact_facebook')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('external-link-dialog')), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('external-link-cancel')));
      await t.pumpAndSettle();
      await t.pumpWidget(const SizedBox());
    });
  });

  testWidgets('a value that is not a link is not tappable', (t) async {
    await mockNetworkImagesFor(() async {
      t.view.physicalSize = const Size(900, 2600);
      t.view.devicePixelRatio = 1.0;
      addTearDown(t.view.reset);
      final details = await _details(_about(website: 'my page'));
      await t.pumpWidget(ProviderScope(
          child: MaterialApp(home: Scaffold(body: SingleChildScrollView(child: details)))));
      await t.pump();
      expect(find.byKey(const Key('about_row_links_tap')), findsNothing);
      expect(find.text('my page'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    });
  });
}
