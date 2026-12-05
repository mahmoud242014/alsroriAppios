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
          find.byKey(const ValueKey('profile-name-menu')).evaluate().isEmpty;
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
    final coverCam = t
        .widget<IconButton>(find.byKey(const ValueKey('profile-cover-camera')));
    final avatarCam = t.widget<IconButton>(
        find.byKey(const ValueKey('profile-avatar-camera')));
    expect(coverCam.onPressed, isNull, reason: 'account editing stays held');
    expect(avatarCam.onPressed, isNull, reason: 'account editing stays held');
    expect(coverCam.tooltip, 'Editing your profile is not available yet');
    expect(find.byKey(const Key('profile_details')), findsOneWidget);
    expect(find.textContaining('Male'), findsOneWidget);
    expect(find.byKey(const ValueKey('profile-tabs')), findsOneWidget);
    for (final v in [
      'all',
      'friends',
      'photos',
      'videos',
      'blogs',
      'products',
      'pages',
      'groups',
      'events'
    ]) {
      expect(find.byKey(ValueKey('profile-tab-$v')), findsOneWidget,
          reason: 'tab $v');
    }
    final all =
        t.widget<ActionChip>(find.byKey(const ValueKey('profile-tab-all')));
    expect(all.onPressed, isNull, reason: 'All is this screen');
  });

  testWidgets('the Friends tab opens the friend list', (t) async {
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

  testWidgets('the Store tab asks for the products view', (t) async {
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

  testWidgets('own profile: the name row opens the account list', (t) async {
    SharedPreferences.setMockInitialValues({});
    await addAccount(
        user: {'user_id': 9, 'user_name': 'mahmoud'}, token: 'tok-a');
    await addAccount(
        user: {'user_id': 12, 'user_name': 'sara'}, token: 'tok-b');
    await pumpProfile(t, {
      'user_id': 9,
      'user_name': 'x',
      'user_fullname': 'X Y',
      'friends_count': 0,
      'is_me': 1,
    });

    expect(find.byKey(const ValueKey('profile-accounts')), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('profile-accounts')));
    await t.pumpAndSettle();

    expect(find.byKey(const Key('account_9')), findsOneWidget);
    expect(find.byKey(const Key('account_12')), findsOneWidget);
    expect(find.byKey(const Key('add_account')), findsOneWidget);
  });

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

    expect(find.byKey(const ValueKey('profile-accounts')), findsNothing);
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
    await t.tap(find.byKey(const ValueKey('profile-name-menu')));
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
    expect(find.byKey(const Key('profile_details')), findsNothing);
    expect(find.byKey(const ValueKey('profile-name-menu')), findsNothing);
    expect(find.byKey(const ValueKey('profile-tabs')), findsOneWidget);
  });
}
