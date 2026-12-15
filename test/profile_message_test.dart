import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:alsrori_app/providers/feed_provider.dart';
import 'package:alsrori_app/screens/feed/profile_screen.dart';
import 'package:alsrori_app/modals/report_modal.dart';
import 'support/highlights_stub.dart';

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
  setUp(() => stubHighlights());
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
      expect(find.byKey(const ValueKey('profile_secondary_action')), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('profile_secondary_action')));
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
    /* the second header button is Create on your own profile: the key is the same control, the
       label is what differs, and Message is what must not be offered */
    expect(find.text('Message'), findsNothing);
    expect(find.byKey(const ValueKey('profile-menu')), findsNothing,
        reason: 'no block menu on your own profile');
  });

  test('connectSucceeded: needs HTTP 200 + status success + empty data; callback/malformed are failures', () {
    Map r(Object? body, [int code = 200]) => {'statusCode': code, 'body': body};
    final okBody = {'status': 'success', 'data': [], 'timestamp': '2026-11-29 10:00:00'};
    expect(connectSucceeded(r(okBody)), isTrue);
    expect(connectSucceeded(r({'status': 'success'})), isFalse, reason: 'missing data is rejected');
    expect(connectSucceeded(r({'status': 'success', 'data': null})), isFalse);
    expect(connectSucceeded(r({'status': 'success', 'data': {}})), isFalse, reason: 'deployed envelope uses an empty list');
    expect(connectSucceeded(r({'callback': "modal('#modal-login')"})), isFalse, reason: 'website login callback');
    expect(connectSucceeded(r({...okBody, 'callback': 'x'})), isFalse);
    expect(connectSucceeded(r([])), isFalse, reason: 'bare empty array is not the token envelope');
    expect(connectSucceeded(r(null)), isFalse);
    expect(connectSucceeded(r('ok')), isFalse);
    expect(connectSucceeded(r({'status': 'error', 'message': 'x'})), isFalse);
    expect(connectSucceeded(r({'status': 'success', 'data': [1]})), isFalse, reason: 'unexpected data payload');
    for (final c in [400, 403, 404, 500]) {
      expect(connectSucceeded(r({'status': 'error', 'message': 'no'}, c)), isFalse);
      expect(connectSucceeded(r(okBody, c)), isFalse, reason: 'status $c is never success');
    }
    expect(connectSucceeded({'statusCode': 200}), isFalse);
  });

  testWidgets('menu offers Report (opens the report sheet for handle user) and Block', (t) async {
    await pumpProfile(t, {
      'user_id': '2',
      'user_fullname': 'X Y',
      'friends_count': 0,
      'friendship': 'none',
      'is_me': false
    });
    expect(find.byKey(const ValueKey('profile-menu')), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('profile-menu')));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('profile-block')), findsOneWidget);
    expect(find.byKey(const ValueKey('profile-report')), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('profile-report')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    final m = t.widget<ReportContentModal>(find.byType(ReportContentModal));
    expect(m.handle, 'user');
    expect(m.id, '2');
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

    testWidgets('failed block keeps the profile, shows an error and offers no retry', (t) async {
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
      expect(find.text('Retry'), findsNothing,
          reason: 'no blind retry: the server may have applied the block');
      expect(find.text('Could not complete the action'), findsOneWidget);
    });
  });
}
