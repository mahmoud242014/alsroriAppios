import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:alsrori_app/providers/feed_provider.dart';
import 'package:alsrori_app/screens/feed/money_gifts.dart';
import 'package:alsrori_app/screens/feed/profile_screen.dart';
import 'package:alsrori_app/screens/feed/wallet_actions.dart';
import 'support/highlights_stub.dart';

final _eventIdRe = RegExp(r'^[A-Za-z0-9_-]{8,64}$');

void _noop() {}

void main() {
  group('MoneyStatus flags', () {
    test('flags parse only as 1/true, everything else stays off', () {
      expect(
          MoneyStatus.fromBody({
            'statusCode': 200,
            'body': {
              'data': {'transfers_app_enabled': 1, 'gifts_app_enabled': true}
            }
          }).transfers,
          true);
      expect(
          MoneyStatus.fromBody({
            'statusCode': 200,
            'body': {
              'data': {'transfers_app_enabled': 1, 'gifts_app_enabled': true}
            }
          }).gifts,
          true);
      for (final r in <Map<String, dynamic>>[
        {'statusCode': 400, 'body': {}},
        {'statusCode': 200, 'body': {}},
        {
          'statusCode': 200,
          'body': {'data': 'x'}
        },
        {
          'statusCode': 200,
          'body': {
            'data': {'transfers_app_enabled': 0, 'gifts_app_enabled': 0}
          }
        },
        {
          'statusCode': 200,
          'body': {
            'data': {'transfers_app_enabled': 'yes', 'gifts_app_enabled': 2}
          }
        },
      ]) {
        final s = MoneyStatus.fromBody(r);
        expect(s.transfers, false);
        expect(s.gifts, false);
      }
    });

    testWidgets('wallet_send hides unless the app flag is on', (t) async {
      const w = <String, dynamic>{
        'balance': 20.5,
        'balance_formatted': 'E20.50',
        'pin_set': true,
        'transfer': {'enabled': true, 'max': 5, 'max_formatted': 'E5.00'},
        'convert_sources': [],
      };
      t.view.physicalSize = const Size(640, 1800);
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      await t.pumpWidget(const MaterialApp(
          home: Scaffold(
              body: SingleChildScrollView(
                  child: WalletActions(data: w, onChanged: _noop)))));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('wallet_send')), findsNothing); // flag missing: hidden
      await t.pumpWidget(const MaterialApp(
          home: Scaffold(
              body: SingleChildScrollView(
                  child: WalletActions(
                      data: w, onChanged: _noop, transfersAppEnabled: true)))));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('wallet_send')), findsOneWidget);
    });
  });

  test('gift image URLs: absolute kept, relative prefixed, empty stays empty', () {
    expect(giftImageUrl('https://x.test/a.png'), 'https://x.test/a.png');
    expect(giftImageUrl('content/uploads/a.png'),
        'https://alsrori.com/content/uploads/a.png');
    expect(giftImageUrl(''), '');
  });

  group('SendGiftSheet', () {
    late List<Map<String, dynamic>> calls;
    Map<String, dynamic> reply = {
      'statusCode': 200,
      'body': {'data': {}}
    };
    Map<String, dynamic> catalog = {
      'statusCode': 200,
      'body': {
        'data': {
          'gifts': [
            {'gift_id': 'g1', 'points': 50, 'price': 150, 'price_formatted': '150 ج.م', 'image': ''},
            {'gift_id': 'g2', 'points': 100, 'price': 300, 'price_formatted': '300 ج.م', 'image': ''},
          ],
          'cost_in_points': 1,
          'can_send': 1,
          'viewer_points': 800,
          'wallet_balance_formatted': '1000 ج.م',
          'app_enabled': 1,
        }
      }
    };
    final oldFetch = giftsFetcher;

    setUp(() {
    stubHighlights();
      calls = [];
      reply = {
        'statusCode': 200,
        'body': {'data': {}}
      };
      catalog = {
        'statusCode': 200,
        'body': {
          'data': {
            'gifts': [
              {'gift_id': 'g1', 'points': 50, 'price': 150, 'price_formatted': '150 ج.م', 'image': ''},
              {'gift_id': 'g2', 'points': 100, 'price': 300, 'price_formatted': '300 ج.م', 'image': ''},
            ],
            'cost_in_points': 1,
            'can_send': 1,
            'viewer_points': 800,
            'wallet_balance_formatted': '1000 ج.م',
            'app_enabled': 1,
          }
        }
      };
      giftsFetcher = (p) async => catalog;
    });
    tearDown(() => giftsFetcher = oldFetch);

    Future<Map<String, dynamic>> fake(String p, Map<String, dynamic> b) async {
      calls.add({'path': p, ...b});
      return reply;
    }

    Future<void> pumpSheet(WidgetTester t, {Key? key}) async {
      await t.pumpWidget(MaterialApp(
          home: Scaffold(
              body: SendGiftSheet(
                  key: key,
                  to: const {'user_id': 9, 'user_fullname': 'Sam Test'},
                  post: fake))));
      await t.pumpAndSettle();
    }

    testWidgets('catalog, viewer points, confirm, payload with event_id', (t) async {
      await pumpSheet(t);
      expect(find.byKey(const Key('gift_g1')), findsOneWidget);
      expect(find.byKey(const Key('gift_g2')), findsOneWidget);
      expect(find.text('Balance: 1000 ج.م'), findsOneWidget,
          reason: 'the balance is the site\'s string, not a points figure');
      expect(find.byKey(const Key('gift_go')), findsOneWidget);
      await t.tap(find.byKey(const Key('gift_go'))); // nothing picked: disabled
      await t.pumpAndSettle();
      expect(calls, isEmpty);
      await t.tap(find.byKey(const Key('gift_g1')));
      await t.pump();
      await t.enterText(find.byKey(const Key('gift_pin')), '12345678');
      await t.tap(find.byKey(const Key('gift_go')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('gift-confirm')), findsOneWidget);
      expect(find.textContaining('Sam Test'), findsOneWidget);
      expect(find.textContaining('150 ج.م'), findsWidgets,
          reason: 'the confirm names the site\'s price in money, not points');
      await t.tap(find.byKey(const ValueKey('gift_confirm')));
      await t.pumpAndSettle();
      expect(calls.length, 1);
      expect(calls[0]['path'], 'feed/gift/send');
      expect(calls[0]['user_id'], '9');
      expect(calls[0]['gift_id'], 'g1');
      expect(calls[0]['event_id'] as String, matches(_eventIdRe));
      /* a success keeps the sheet open with the balance the site now reports, so the number he is
         looking at is the number he has */
      expect(find.byType(SendGiftSheet), findsOneWidget);
      expect(find.byKey(const Key('gift_sent_note')), findsOneWidget);
      expect(find.byType(AlertDialog), findsNothing);
    });

    testWidgets('a refusal that arrives as HTTP 200 is a refusal, and the gift stays picked',
        (t) async {
      var sentCallbacks = 0;
      await t.pumpWidget(MaterialApp(
          home: Scaffold(
              body: SendGiftSheet(
                  to: const {'user_id': 9, 'user_fullname': 'Sam Test'},
                  post: (p, b) async {
                    calls.add({'path': p, ...b});
                    /* the site's real refusal shape: 200, status error, its own Arabic message */
                    return {
                      'statusCode': 200,
                      'body': {
                        'status': 'error',
                        'message': 'رصيد المحفظة مش كافي: سعر الهدية ج150.00 ورصيدك ج28.00'
                      }
                    };
                  },
                  onSent: (_) => sentCallbacks++))));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('gift_g1')));
      await t.pump();
      await t.enterText(find.byKey(const Key('gift_pin')), '12345678');
      await t.tap(find.byKey(const Key('gift_go')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('gift_confirm')));
      await t.pumpAndSettle();
      expect(find.text('رصيد المحفظة مش كافي: سعر الهدية ج150.00 ورصيدك ج28.00'), findsOneWidget,
          reason: 'his language, from the site, in the sheet');
      expect(find.byType(SendGiftSheet), findsOneWidget, reason: 'the sheet does not close');
      expect(find.byKey(const Key('gift_sent_note')), findsNothing,
          reason: 'nothing says sent when the site refused');
      expect(sentCallbacks, 0, reason: 'no gift is drawn for a gift that was not sent');
    });

    testWidgets('explicit retry reuses the event_id; changing the gift makes a new one',
        (t) async {
      await pumpSheet(t);
      reply = {'statusCode': 400, 'body': {'message': 'Not enough points'}};
      await t.tap(find.byKey(const Key('gift_g1')));
      await t.pump();
      await t.enterText(find.byKey(const Key('gift_pin')), '12345678');
      await t.tap(find.byKey(const Key('gift_go')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('gift_confirm')));
      await t.pumpAndSettle();
      expect(calls.length, 1);
      expect(find.text('Not enough points'), findsOneWidget);
      final first = calls[0]['event_id'] as String;
      /* same gift, explicit retry: the same event_id goes again (server replays a landed one) */
      reply = {'statusCode': 400, 'body': {'message': 'Not enough points'}};
      await t.enterText(find.byKey(const Key('gift_pin')), '12345678');
      await t.tap(find.byKey(const Key('gift_go')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('gift_confirm')));
      await t.pumpAndSettle();
      expect(calls.length, 2);
      expect(calls[1]['event_id'], first);
      /* a different gift is a new action: new event_id */
      await t.tap(find.byKey(const Key('gift_g2')));
      await t.pump();
      await t.enterText(find.byKey(const Key('gift_pin')), '12345678');
      await t.tap(find.byKey(const Key('gift_go')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('gift_confirm')));
      await t.pumpAndSettle();
      expect(calls.length, 3);
      expect(calls[2]['event_id'], isNot(first));
    });

    testWidgets('unknown outcome: no resend, button back, same id on explicit retry',
        (t) async {
      var boom = true;
      Future<Map<String, dynamic>> throwing(
          String p, Map<String, dynamic> b) async {
        calls.add({'path': p, ...b});
        if (boom) throw 'network lost';
        return {
          'statusCode': 200,
          'body': {'data': {}, 'replay': true}
        };
      }

      await t.pumpWidget(MaterialApp(
          home: Scaffold(
              body: SendGiftSheet(
                  to: const {'user_id': 9, 'user_name': 'sam'},
                  post: throwing))));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('gift_g1')));
      await t.pump();
      await t.enterText(find.byKey(const Key('gift_pin')), '12345678');
      await t.tap(find.byKey(const Key('gift_go')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('gift_confirm')));
      await t.pumpAndSettle();
      expect(calls.length, 1); // one attempt only, nothing automatic after the loss
      expect(find.byKey(const Key('gift_go')), findsOneWidget); // not stuck busy
      final first = calls[0]['event_id'] as String;
      boom = false;
      await t.enterText(find.byKey(const Key('gift_pin')), '12345678');
      await t.tap(find.byKey(const Key('gift_go')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('gift_confirm')));
      await t.pumpAndSettle();
      expect(calls.length, 2);
      expect(calls[1]['event_id'], first); // replay answer reads as success
      expect(find.byKey(const Key('gift_sent_note')), findsOneWidget);
    });

    testWidgets('closed gates: app flag off and can_send off show their own text',
        (t) async {
      catalog = {
        'statusCode': 200,
        'body': {
          'data': {'gifts': [], 'can_send': 1, 'viewer_points': 0, 'app_enabled': 0}
        }
      };
      await pumpSheet(t);
      expect(find.text('Gifts are not available right now.'), findsOneWidget);
      catalog = {
        'statusCode': 200,
        'body': {
          'data': {
            'gifts': [
              {'gift_id': 'g1', 'points': 50, 'image': ''}
            ],
            'can_send': 0,
            'viewer_points': 0,
            'app_enabled': 1
          }
        }
      };
      await pumpSheet(t, key: UniqueKey());
      expect(find.text('You cannot send gifts right now.'), findsOneWidget);
    });
  });

  group('ReceivedGiftsScreen', () {
    testWidgets('paged list: offset follows what is shown, has_more drives the button',
        (t) async {
      final queries = <Map<String, String>>[];
      final pages = [
        {
          'statusCode': 200,
          'body': {
            'data': [
              {'id': 1, 'gift_id': 'g1', 'points': 50, 'image': '', 'user_name': 'sam', 'user_fullname': 'Sam Test'},
              {'id': 2, 'gift_id': 'g2', 'points': 100, 'image': '', 'user_name': 'nora', 'user_fullname': ''},
            ],
            'has_more': 1,
          }
        },
        {
          'statusCode': 200,
          'body': {
            'data': [
              {'id': 3, 'gift_id': 'g1', 'points': 25, 'image': '', 'user_name': 'omar', 'user_fullname': 'Omar K'},
            ],
            'has_more': 0,
          }
        },
      ];
      var i = 0;
      Future<Map<String, dynamic>> fetch(String p, Map<String, String> q) async {
        queries.add(q);
        return pages[i < pages.length - 1 ? i++ : i];
      }

      await t.pumpWidget(
          MaterialApp(home: ReceivedGiftsScreen(fetcher: fetch)));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('gift_received_1')), findsOneWidget);
      expect(find.text('Sam Test'), findsOneWidget);
      expect(find.text('nora'), findsOneWidget); // falls back to the username
      expect(queries.single['offset'], '0');
      await t.tap(find.byKey(const Key('gifts_received_more')));
      await t.pumpAndSettle();
      expect(queries.last['offset'], '2');
      expect(find.byKey(const Key('gift_received_3')), findsOneWidget);
      expect(find.byKey(const Key('gifts_received_more')), findsNothing);
    });

    testWidgets('empty list says so', (t) async {
      Future<Map<String, dynamic>> fetch(String p, Map<String, String> q) async =>
          {
            'statusCode': 200,
            'body': {'data': [], 'has_more': 0}
          };
      await t.pumpWidget(
          MaterialApp(home: ReceivedGiftsScreen(fetcher: fetch)));
      await t.pumpAndSettle();
      expect(find.text('No gifts yet.'), findsOneWidget);
    });
  });

  group('profile send money / send gift / received gifts entries', () {
    Future<void> pumpProfile(WidgetTester t, Map<String, dynamic> profile,
        MoneyStatus ms) async {
      t.view.physicalSize = const Size(1200, 3000);
      t.view.devicePixelRatio = 3;
      addTearDown(t.view.reset);
      await t.pumpWidget(ProviderScope(
        key: UniqueKey(),
        overrides: [
          profileProvider.overrideWith(
              (ref, u) async => {'profile': profile, 'posts': [], 'has_more': false}),
          moneyStatusProvider.overrideWith((ref) async => ms),
        ],
        child: const MaterialApp(home: ProfileScreen(username: 'x')),
      ));
      await t.pumpAndSettle();
    }

    const other = {
      'user_id': 9,
      'user_name': 'x',
      'user_fullname': 'X Y',
      'friends_count': 0,
      'friendship': 'add',
      'following': 'follow',
    };

    testWidgets('both flags on: send money and send gift show on another profile',
        (t) async {
      await pumpProfile(
          t, other, const MoneyStatus(transfers: true, gifts: true));
      expect(find.byKey(const ValueKey('profile-send-money')), findsOneWidget);
      expect(find.byKey(const ValueKey('profile-send-gift')), findsOneWidget);
    });

    testWidgets('flags off: hidden, per flag', (t) async {
      await pumpProfile(
          t, other, const MoneyStatus(transfers: true, gifts: false));
      expect(find.byKey(const ValueKey('profile-send-money')), findsOneWidget);
      expect(find.byKey(const ValueKey('profile-send-gift')), findsNothing);
      await pumpProfile(
          t, other, const MoneyStatus(transfers: false, gifts: true));
      expect(find.byKey(const ValueKey('profile-send-money')), findsNothing);
      expect(find.byKey(const ValueKey('profile-send-gift')), findsOneWidget);
      await pumpProfile(t, other, const MoneyStatus());
      expect(find.byKey(const ValueKey('profile-send-money')), findsNothing);
      expect(find.byKey(const ValueKey('profile-send-gift')), findsNothing);
    });

    testWidgets('own profile: gifts received entry follows the gifts flag',
        (t) async {
      const me = {
        'user_id': 1,
        'user_name': 'me',
        'user_fullname': 'Me',
        'is_me': true,
        'friendship': 'me',
        'friends_count': 0,
        'editable': <String, dynamic>{},
      };
      await pumpProfile(t, me, const MoneyStatus(gifts: true));
      expect(find.byKey(const ValueKey('profile-gifts-received')), findsOneWidget);
      expect(find.byKey(const ValueKey('profile-send-money')), findsNothing);
      await pumpProfile(t, me, const MoneyStatus());
      expect(find.byKey(const ValueKey('profile-gifts-received')), findsNothing);
    });
  });

  group('SendMoneyScreen event_id and pre-chosen recipient', () {
    late List<Map<String, dynamic>> calls;
    Map<String, dynamic> reply = {
      'statusCode': 400,
      'body': {'message': 'no'}
    };

    setUp(() {
      calls = [];
      reply = {
        'statusCode': 400,
        'body': {'message': 'no'}
      };
    });

    Future<Map<String, dynamic>> fake(String p, Map<String, dynamic> b) async {
      calls.add({'path': p, ...b});
      return reply;
    }

    Future<void> pumpSend(WidgetTester t) async {
      t.view.physicalSize = const Size(640, 1800);
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(
          home: SendMoneyScreen(
              maxLabel: 'E5.00',
              max: 5,
              balance: 20.5,
              balanceLabel: 'E20.50',
              post: fake,
              to: const {'user_id': 7, 'user_name': 'sam', 'user_fullname': 'Sam Test'})));
      await t.pumpAndSettle();
    }

    Future<void> attempt(WidgetTester t, String amount) async {
      await t.enterText(find.byKey(const Key('send_amount')), amount);
      await t.tap(find.byKey(const Key('send_go')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('send_confirm')));
      await t.pumpAndSettle();
    }

    testWidgets('recipient pre-chosen, event_id stable on retry, new on new action',
        (t) async {
      await pumpSend(t);
      expect(find.byKey(const Key('send_search')), findsNothing);
      expect(find.text('Sam Test'), findsOneWidget);
      await t.enterText(find.byKey(const Key('send_pin')), '12345678');
      await attempt(t, '3');
      expect(calls.length, 1);
      expect(calls[0]['path'], 'feed/wallet/transfer');
      expect(calls[0]['user_id'], '7');
      expect(calls[0]['amount'], '3');
      expect(calls[0]['event_id'] as String, matches(_eventIdRe));
      /* same recipient + amount, explicit retry after the 400: same event_id (wrong PIN
         or a lost answer must not burn it) */
      await attempt(t, '3');
      expect(calls.length, 2);
      expect(calls[1]['event_id'], calls[0]['event_id']);
      /* a changed amount is a new action: new event_id */
      await attempt(t, '4');
      expect(calls.length, 3);
      expect(calls[2]['event_id'], isNot(calls[0]['event_id']));
    });
  });
}
