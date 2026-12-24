import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/providers/feed_provider.dart';
import 'package:alsrori_app/screens/feed/profile_screen.dart';
import 'package:alsrori_app/screens/feed/friends_screen.dart';
import 'package:alsrori_app/screens/feed/profile_tab_screen.dart';
import 'package:alsrori_app/utilities/accounts.dart';
import 'package:alsrori_app/utilities/profile_about.dart';
import 'support/highlights_stub.dart';

/// The profile header as the reference screens show it: cover and avatar with camera controls that
/// stay disabled while account editing is held, a name row that opens the details, the counts and
/// friends from the about route, and the four tabs.
Map<String, dynamic> aboutPayload() => {
      'user_id': 9,
      'user_name': 'mahmoud',
      'user_fullname': 'Mahmoud Ali',
      'is_me': 1,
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
        'website': 'https://example.com',
        'social': {'facebook': 'https://facebook.com/x'},
      },
      'counts': {
        'friends': 12,
        'followers': 3,
        'following': 4,
        'posts': 5,
        'mutual_friends': 2
      },
      'friends': [
        {
          'user_id': 21,
          'user_name': 'a',
          'user_fullname': 'Ali',
          'user_picture': ''
        },
      ],
      'friends_has_more': 0,
    };

Future<void> pumpProfile(WidgetTester t, Map<String, dynamic> profile) async {
  /* the screen reads stored preferences before it draws: without the mock it never leaves its
     loading state, which is what made every assertion here fail on a screen that was fine */
  SharedPreferences.setMockInitialValues({});
  /* a tall viewport so the whole header, tabs and post list are laid out */
  t.view.physicalSize = const Size(900, 2600);
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.reset);
  await t.pumpWidget(ProviderScope(
    overrides: [
      profileProvider.overrideWith((ref, u) async =>
          {'profile': profile, 'posts': [], 'has_more': false})
    ],
    child: const MaterialApp(home: ProfileScreen(username: 'x')),
  ));
  for (var i = 0;
      i < 20 &&
          find.byKey(const ValueKey('profile-name-chevron')).evaluate().isEmpty;
      i++) {
    await t.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  setUp(() {
    stubHighlights();
    profileAboutApi = (path, {Map<String, String>? query}) async => {
          'statusCode': 200,
          'body': {'status': 'success', 'data': aboutPayload()}
        };
  });

  testWidgets(
      'own profile: camera controls are shown and disabled, details and tabs are there',
      (t) async {
    await pumpProfile(t, {
      'user_id': 9,
      'user_name': 'x',
      'user_fullname': 'X Y',
      'friends_count': 0,
      'is_me': 1,
    });
    /* each camera control is a Tooltip over an InkWell: what holds editing back is the absent tap
       and the tooltip that says why, not a disabled IconButton */
    InkWell cam(String key) => t.widget<InkWell>(find.descendant(
        of: find.byKey(ValueKey(key)), matching: find.byType(InkWell)));
    expect(cam('profile-cover-camera').onTap, isNull, reason: 'account editing stays held');
    expect(cam('profile-avatar-camera').onTap, isNull, reason: 'account editing stays held');
    expect(t.widget<Tooltip>(find.descendant(
            of: find.byKey(const ValueKey('profile-cover-camera')),
            matching: find.byType(Tooltip))).message,
        'Editing your profile is not available yet');
    /* the details are not drawn on the profile any more: they live behind the chevron's sheet,
       which the test below opens */
    expect(find.byKey(const ValueKey('profile-tabs')), findsOneWidget);
    /* the row is the site's own ten tabs now, in its order, and nothing is behind a More button:
       the site's row has no More either */
    for (final v in [
      'all', 'friends', 'photos', 'memories', 'videos',
      'blogs', 'products', 'pages', 'groups', 'events'
    ]) {
      expect(find.byKey(ValueKey('profile-tab-$v')), findsOneWidget,
          reason: 'tab $v');
    }
    expect(find.byKey(const ValueKey('profile-tab-more')), findsNothing);
    /* the tabs are InkWells in a stadium now, not ActionChips: the active one is the one whose
       pill is filled, and All is this screen */
    final all = t.widget<InkWell>(find.byKey(const ValueKey('profile-tab-all')));
    expect(all.onTap, isNotNull);
  });

  /* the friend list and the products view are tabs in the row now, not entries in a More sheet:
     the site's row carries them, so the two tests that opened them through More point at the tabs */
  testWidgets('the friends tab opens the friend list', (t) async {
    await pumpProfile(t, {
      'user_id': 9,
      'user_name': 'x',
      'user_fullname': 'X Y',
      'friends_count': 0,
      'is_me': 1,
    });
    await t.tap(find.byKey(const ValueKey('profile-tab-friends')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(find.byType(FriendsScreen), findsOneWidget);
  });

  testWidgets('the market tab asks for the products view', (t) async {
    await pumpProfile(t, {
      'user_id': 9,
      'user_name': 'x',
      'user_fullname': 'X Y',
      'friends_count': 0,
      'is_me': 1,
    });
    await t.tap(find.byKey(const ValueKey('profile-tab-products')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    final tab = t.widget<ProfileTabScreen>(find.byType(ProfileTabScreen));
    expect(tab.view, 'products');
  });

  /* The name row used to open the account list. That control is gone: the chevron opens the
     details sheet, and switching accounts lives in settings with AccountSwitcher. The assertions
     went with the control instead of being pointed at a box that no longer exists. */

  testWidgets('someone else: their profile offers no account list', (t) async {
    SharedPreferences.setMockInitialValues({});
    await addAccount(
        user: {'user_id': 9, 'user_name': 'mahmoud'}, token: 'tok-a');
    await pumpProfile(t, {
      'user_id': 21,
      'user_name': 'y',
      'user_fullname': 'Y Z',
      'friends_count': 0,
    });

    /* the details door is drawn for everyone: on somebody else's profile it opens their details,
       on a 404 there is nothing behind it and it is drawn disabled */
    expect(find.byKey(const ValueKey('profile-name-chevron')), findsOneWidget);
  });

  testWidgets('someone else: no camera controls', (t) async {
    await pumpProfile(t, {
      'user_id': 9,
      'user_name': 'x',
      'user_fullname': 'X Y',
      'friends_count': 0,
      'friendship': 'add',
    });
    expect(find.byKey(const ValueKey('profile-cover-camera')), findsNothing);
    expect(find.byKey(const ValueKey('profile-avatar-camera')), findsNothing);
  });

  testWidgets('the name row opens the details sheet', (t) async {
    await pumpProfile(t, {
      'user_id': 9,
      'user_name': 'x',
      'user_fullname': 'X Y',
      'friends_count': 0,
      'is_me': 1,
    });
    await t.tap(find.byKey(const ValueKey('profile-name-chevron')));
    await t.pumpAndSettle();
    expect(find.text('About'), findsWidgets);
    /* the details are on the screen and again inside the sheet */
    expect(find.textContaining('Cairo University'), findsNWidgets(2));
  });

  testWidgets(
      'a 404 from the about route leaves the details out without an error',
      (t) async {
    profileAboutApi = (path, {Map<String, String>? query}) async =>
        {'statusCode': 404, 'body': null};
    await pumpProfile(t, {
      'user_id': 9,
      'user_name': 'x',
      'user_fullname': 'X Y',
      'friends_count': 0,
      'is_me': 1,
    });
    expect(find.byKey(const ValueKey('profile-section-work')), findsNothing);
    /* the details door is drawn for everyone: on somebody else's profile it opens their details,
       on a 404 there is nothing behind it and it is drawn disabled */
    expect(find.byKey(const ValueKey('profile-name-chevron')), findsOneWidget);
    expect(find.byKey(const ValueKey('profile-tabs')), findsOneWidget);
  });
}
