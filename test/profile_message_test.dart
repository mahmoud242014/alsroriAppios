import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:alsrori_app/providers/feed_provider.dart';
import 'package:alsrori_app/screens/feed/profile_screen.dart';

Future<void> pumpProfile(WidgetTester t, Map<String, dynamic> profile) async {
  await t.pumpWidget(ProviderScope(
    overrides: [
      profileProvider.overrideWith((ref, u) async =>
          {'profile': profile, 'posts': [], 'has_more': false})
    ],
    child: const MaterialApp(home: ProfileScreen(username: 'x')),
  ));
  await t.pumpAndSettle();
}

void main() {
  tearDown(() {});
  test('chat user map: all strings, nothing invented', () {
    final u = chatUserFromProfile(
        {'user_id': 9, 'user_fullname': 'X Y', 'user_picture': null});
    expect(u, {
      'user_id': '9',
      'user_fullname': 'X Y',
      'user_picture': '',
      'user_is_online': '0',
      'user_last_seen': ''
    });
  });

  for (final friendship in ['add', 'remove', 'cancel', 'request']) {
    testWidgets(
        'Message button on another user ($friendship) opens that user chat only',
        (t) async {
      final opened = <Map>[];
      final old = profileOpenChat;
      profileOpenChat = (c, p) async => opened.add(p);
      addTearDown(() => profileOpenChat = old);
      await pumpProfile(t, {
        'user_id': 9,
        'user_name': 'x',
        'user_fullname': 'X Y',
        'friends_count': 0,
        'friendship': friendship,
        'following': 'follow'
      });
      expect(find.byKey(const ValueKey('profile-message')), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('profile-message')));
      await t.pump();
      expect(opened.length, 1);
      expect(opened.single['user_id'], 9);
    });
  }

  testWidgets('own profile has no Message button', (t) async {
    await pumpProfile(t, {
      'user_id': 1,
      'user_name': 'me',
      'user_fullname': 'Me',
      'friends_count': 0,
      'friendship': 'me',
      'is_me': true,
      'editable': {}
    });
    expect(find.byKey(const ValueKey('profile-message')), findsNothing);
    expect(find.byKey(const ValueKey('profile-menu')), findsNothing,
        reason: 'no block menu on your own profile');
  });

  group('block from the profile menu', () {
    Future<void> openMenu(WidgetTester t) async {
      await t.tap(find.byKey(const ValueKey('profile-menu')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('profile-block')));
      await t.pumpAndSettle();
    }

    testWidgets(
        'confirm sends exactly one block for that user; cancel sends nothing',
        (t) async {
      final sent = <String>[];
      final old = profileBlockApi;
      profileBlockApi = (id) async {
        sent.add(id);
        return true;
      };
      addTearDown(() => profileBlockApi = old);
      await pumpProfile(t, {
        'user_id': 9,
        'user_name': 'x',
        'user_fullname': 'X Y',
        'friends_count': 0,
        'friendship': 'add',
        'following': 'follow'
      });
      await openMenu(t);
      expect(find.byKey(const ValueKey('block-confirm')), findsOneWidget);
      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
      expect(sent, isEmpty);
      await openMenu(t);
      await t.tap(find.byKey(const ValueKey('block-yes')));
      await t.pumpAndSettle();
      expect(sent, ['9']);
    });

    testWidgets('failed block keeps the profile and offers Retry', (t) async {
      final old = profileBlockApi;
      var calls = 0;
      profileBlockApi = (id) async {
        calls++;
        return false;
      };
      addTearDown(() => profileBlockApi = old);
      await pumpProfile(t, {
        'user_id': 9,
        'user_name': 'x',
        'user_fullname': 'X Y',
        'friends_count': 0,
        'friendship': 'add',
        'following': 'follow'
      });
      await openMenu(t);
      await t.tap(find.byKey(const ValueKey('block-yes')));
      await t.pumpAndSettle();
      expect(calls, 1);
      expect(find.text('X Y'), findsOneWidget, reason: 'still on the profile');
      expect(find.text('Retry'), findsOneWidget);
    });
  });
}
