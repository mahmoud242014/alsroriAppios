import 'dart:convert';
import 'dart:io';

import 'package:easy_localization/src/localization.dart' show Localization;
import 'package:easy_localization/src/translations.dart' show Translations;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:network_image_mock/network_image_mock.dart';

import 'package:alsrori_app/utilities/profile_about.dart';
import 'package:alsrori_app/widgets/profile_details.dart';

/// The profile about route: what it parses, what it shows, and what it refuses to invent.
void _load(Locale locale, String file) {
  final map = jsonDecode(File('assets/translations/$file').readAsStringSync()) as Map<String, dynamic>;
  Localization.load(locale, translations: Translations(map));
}

Widget _app(Widget child) => MaterialApp(home: Scaffold(body: SingleChildScrollView(child: child)));

Map<String, dynamic> _full({bool visible = true}) => {
      'user_id': 9,
      'user_name': 'mahmoud',
      'user_fullname': 'Mahmoud Ali',
      'is_me': false,
      'we_friends': true,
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
        'work': {'title': 'Engineer', 'place': 'Alsrori', 'url': 'https://alsrori.com'},
        'education': {'major': 'CS', 'school': 'Cairo University', 'class': '2017'},
        'location': {'city': 'Cairo', 'hometown': 'Giza'},
        'website': 'https://example.com',
        'social': {'facebook': 'https://facebook.com/x', 'twitter': null},
      },
      'counts': {'friends': 12, 'followers': 3, 'following': 4, 'posts': 5, 'mutual_friends': 2},
      'friends': [
        {'user_id': 21, 'user_name': 'a', 'user_fullname': 'Ali', 'user_picture': '', 'user_verified': 1, 'mutual_count': 2},
        {'user_id': 0, 'user_name': 'broken'},
      ],
      'friends_has_more': 1,
    };

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    _load(const Locale('en', 'US'), 'en-US.json');
  });

  Map<String, dynamic> ok(dynamic data) => {'statusCode': 200, 'body': {'status': 'success', 'data': data}};

  test('reads the whole about payload', () async {
    profileAboutApi = (path, {Map<String, String>? query}) async {
      expect(query!['user_id'], '9');
      return ok(_full());
    };
    final r = await ProfileAboutClient().load(userId: 9);
    expect(r.loaded, true);
    final a = r.about!;
    expect(a.userId, 9);
    expect(a.weFriends, true);
    expect(a.visible.work, true);
    expect(a.about.gender, 'Male', reason: 'the name the site gives, never mapped from the id');
    expect(a.about.birthdayDate, '21 November');
    expect(a.about.birthdayAge, 27);
    expect(a.about.relationshipLabel, 'Single');
    expect(a.about.workTitle, 'Engineer');
    expect(a.about.workPlace, 'Alsrori');
    expect(a.about.educationSchool, 'Cairo University');
    expect(a.about.locationCity, 'Cairo');
    expect(a.about.website, 'https://example.com');
    expect(a.about.social.keys, ['facebook'], reason: 'a null network is dropped');
    expect(a.counts.friends, 12);
    expect(a.counts.mutualFriends, 2);
    expect(a.friends.length, 1, reason: 'a friend row without an id is dropped');
    expect(a.friends.first.userId, 21);
    expect(a.friends.first.mutualCount, 2);
    expect(a.friendsHasMore, true);
  });

  test('username is used when no id is given', () async {
    profileAboutApi = (path, {Map<String, String>? query}) async {
      expect(query!['username'], 'mahmoud');
      return ok(_full());
    };
    final r = await ProfileAboutClient().load(username: 'mahmoud');
    expect(r.loaded, true);
  });

  test('404 reads as missing, 400 as bad parameters, anything else as unknown', () async {
    for (final pair in [
      [404, 'missing'],
      [400, 'bad'],
      [500, 'unknown'],
    ]) {
      profileAboutApi = (path, {Map<String, String>? query}) async => {'statusCode': pair[0], 'body': null};
      final r = await ProfileAboutClient().load(userId: 9);
      expect(r.loaded, false);
      expect(r.error, pair[1]);
    }
    profileAboutApi = (path, {Map<String, String>? query}) async => throw Exception('offline');
    final r = await ProfileAboutClient().load(userId: 9);
    expect(r.error, 'unknown');
  });

  test('a request without an id or a username asks for nothing', () async {
    var calls = 0;
    profileAboutApi = (path, {Map<String, String>? query}) async {
      calls++;
      return ok(_full());
    };
    final r = await ProfileAboutClient().load();
    expect(r.error, 'bad');
    expect(calls, 0);
  });

  testWidgets('visible sections show their values, with no invented work dates', (t) async {
    await mockNetworkImagesFor(() async {
      profileAboutApi = (path, {Map<String, String>? query}) async => ok(_full());
      final about = (await ProfileAboutClient().load(userId: 9)).about!;
      await t.pumpWidget(_app(ProfileDetails(about: about)));
      await t.pump();
      /* the rows carry their own keys now; the old single wrapper key is gone */
      expect(find.byKey(const Key('about_section_personal')), findsOneWidget);
      expect(find.textContaining('Male'), findsOneWidget);
      expect(find.textContaining('21 November'), findsOneWidget);
      expect(find.textContaining('Engineer'), findsOneWidget);
      expect(find.text('Private'), findsNothing, reason: 'everything is visible here');
      expect(find.textContaining('2017'), findsOneWidget, reason: 'the class the site sends');
      /* the counts are the header's own chips now, proven in profile_header_test; the details
         widget no longer prints them */
      expect(find.text('0 friends'), findsNothing);
    });
  });

  testWidgets('a section the viewer may not see says Private instead of vanishing', (t) async {
    await mockNetworkImagesFor(() async {
      profileAboutApi = (path, {Map<String, String>? query}) async => ok(_full(visible: false));
      final about = (await ProfileAboutClient().load(userId: 9)).about!;
      await t.pumpWidget(_app(ProfileDetails(about: about)));
      await t.pump();
      /* contact is a list of ways to reach him, not a private row: hidden social links are simply
         not drawn, so it is not in this set */
      for (final k in ['gender', 'birthday', 'relationship', 'work', 'education', 'location', 'links']) {
        expect(find.byKey(Key('about_row_$k')), findsOneWidget, reason: 'the row is kept for $k');
        expect(t.widget<Text>(find.byKey(Key('about_value_$k'))).data, 'Private');
      }
    });
  });

  testWidgets('the friends grid opens a friend and offers see all', (t) async {
    await mockNetworkImagesFor(() async {
      profileAboutApi = (path, {Map<String, String>? query}) async => ok(_full());
      final about = (await ProfileAboutClient().load(userId: 9)).about!;
      ProfileFriend? opened;
      var seeAll = 0;
      await t.pumpWidget(_app(ProfileDetails(
        about: about,
        onOpenFriend: (f) => opened = f,
        onSeeAllFriends: () => seeAll++,
      )));
      await t.pump();
      expect(find.byKey(const Key('profile_friends_grid')), findsOneWidget);
      /* the grid sits below the sections now, so the tile has to be brought into view first */
      await t.ensureVisible(find.byKey(const Key('profile_friend_21')));
      await t.pump();
      await t.tap(find.byKey(const Key('profile_friend_21')));
      expect(opened?.userId, 21);
      await t.ensureVisible(find.byKey(const Key('profile_friends_see_all')));
      await t.pump();
      await t.tap(find.byKey(const Key('profile_friends_see_all')));
      expect(seeAll, 1);
    });
  });
}
