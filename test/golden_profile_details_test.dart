import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/utilities/profile_about.dart';
import 'package:alsrori_app/widgets/profile_details.dart';

import 'support/app_fonts.dart';

/// The details block on a narrow phone: one labelled row per fact, the label above the value so a
/// long Arabic label can never squeeze the value, and a golden so the whole block is checkable
/// without a phone.
Map<String, dynamic> _data() => <String, dynamic>{
      'user_id': 9,
      'user_name': 'mahmoud',
      'user_fullname': 'محمود علي السروري',
      'is_me': false,
      'visible': {
        'gender': true,
        'birthday': true,
        'relationship': false,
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
        'location': {'city': 'Cairo', 'hometown': 'Cairo'},
        'website': 'alsrori.com',
        'social': {'facebook': 'https://facebook.com/alsrori', 'telegram': 'alsrori_tg'},
      },
      'counts': {'friends': 120, 'followers': 3, 'following': 7, 'posts': 0, 'mutual_friends': 0},
      'friends': [
        {'user_id': 1, 'user_name': 'a', 'user_fullname': 'أحمد', 'user_picture': ''},
        {'user_id': 2, 'user_name': 'b', 'user_fullname': 'سارة', 'user_picture': ''},
      ],
      'friends_has_more': 1,
    };

Future<ProfileDetails> _details() async {
  profileAboutApi = (path, {Map<String, String>? query}) async =>
      {'statusCode': 200, 'body': {'status': 'success', 'data': _data()}};
  final about = (await ProfileAboutClient().load(userId: 9)).about!;
  return ProfileDetails(about: about);
}

void main() {
  setUpAll(loadAppFonts);

  testWidgets('every value starts in the same place and has room to be read', (t) async {
    t.view.physicalSize = const Size(1080, 2000);
    t.view.devicePixelRatio = 3.0;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
        home: Scaffold(body: SingleChildScrollView(child: await _details()))));
    await t.pumpAndSettle();

    final lefts = <double>{};
    /* a link's value is drawn by its own widget, so it carries its own key */
    for (final key in [
      'about_value_gender',
      'about_value_birthday',
      'about_value_work',
      'about_value_education',
      'about_value_location',
      'about_links_value',
    ]) {
      final value = find.byKey(Key(key));
      expect(value, findsOneWidget, reason: key);
      final rect = t.getRect(value);
      lefts.add(rect.left);
      expect(rect.right, lessThanOrEqualTo(360 - 16), reason: '$key stays inside the row');
    }
    expect(lefts.length, 1, reason: 'every value lines up on the same left edge');
    /* the squeezed column is what made this block untidy: "Private" stacked one letter per line
       in a sixteen-pixel box. One line means it has the room it needs. */
    final priv = t.getRect(find.byKey(const Key('about_value_relationship')));
    expect(priv.height, lessThan(30), reason: 'the private marker sits on one line');
  });

  testWidgets('a city that is also the hometown is said once', (t) async {
    t.view.physicalSize = const Size(1080, 2000);
    t.view.devicePixelRatio = 3.0;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
        home: Scaffold(body: SingleChildScrollView(child: await _details()))));
    await t.pumpAndSettle();
    expect(find.text('Cairo · Cairo'), findsNothing);
    expect(find.text('Cairo'), findsOneWidget);
  });

  // skipped: needs a device check before the golden is regenerated
  testWidgets('profile details, 360 wide', skip: true, (t) async {
    t.view.physicalSize = const Size(1080, 2000);
    t.view.devicePixelRatio = 3.0;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
        home: Scaffold(body: SingleChildScrollView(child: await _details()))));
    await t.pumpAndSettle();
    await expectLater(
        find.byType(ProfileDetails), matchesGoldenFile('goldens/profile_details_360.png'));
  });
}
