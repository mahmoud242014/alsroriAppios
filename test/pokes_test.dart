import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:network_image_mock/network_image_mock.dart';
import 'package:alsrori_app/providers/feed_provider.dart';
import 'package:alsrori_app/screens/feed/pokes_screen.dart';
import 'package:alsrori_app/screens/feed/profile_screen.dart';
import 'support/highlights_stub.dart';

final _eventIdRe = RegExp(r'^[A-Za-z0-9_-]{8,64}$');

Map<String, dynamic> pokeRow(int id, {int back = 0, String at = ''}) => {
      'user_id': id,
      'user_name': 'u$id',
      'user_fullname': 'User $id',
      'user_picture': 'https://example.com/$id.jpg',
      'poked_at': at,
      'i_poked_back': back,
    };

Map<String, dynamic> okList(List<Map<String, dynamic>> pokes,
        {int enabled = 1, int hasMore = 0}) =>
    {
      'statusCode': 200,
      'body': {
        'data': {'pokes_enabled': enabled, 'pokes': pokes},
        'has_more': hasMore
      }
    };

void main() {
  late Future<Map<String, dynamic>> Function(String, Map<String, String>)
      savedFetch;
  late Future<Map<String, dynamic>> Function(String, Map<String, dynamic>)
      savedPoke;
  setUp(() {
    stubHighlights();
    savedFetch = pokesFetcher;
    savedPoke = poker;
  });
  tearDown(() {
    pokesFetcher = savedFetch;
    poker = savedPoke;
  });

  group('PokesScreen', () {
    testWidgets('renders rows; poke back sends user_id+event_id and flips to Poked; i_poked_back hides the button',
        (t) async {
      final posts = <Map<String, dynamic>>[];
      pokesFetcher = (p, q) async => okList([pokeRow(7), pokeRow(8, back: 1)]);
      poker = (p, body) async {
        posts.add(body);
        return {
          'statusCode': 200,
          'body': {
            'status': 'success',
            'data': {'to_user_id': 7, 'poked': true}
          }
        };
      };
      await mockNetworkImagesFor(() async {
        await t.pumpWidget(const MaterialApp(home: PokesScreen()));
        await t.pumpAndSettle();
        expect(find.byKey(const Key('poke_row_7')), findsOneWidget);
        expect(find.text('User 7'), findsOneWidget);
        expect(find.byKey(const Key('poke_back_7')), findsOneWidget);
        expect(find.byKey(const Key('poke_back_8')), findsNothing);
        expect(find.byKey(const Key('poke_done_8')), findsOneWidget);
        await t.tap(find.byKey(const Key('poke_back_7')));
        await t.pumpAndSettle();
        expect(posts.single['user_id'], '7');
        expect(_eventIdRe.hasMatch('${posts.single['event_id']}'), true);
        expect(find.byKey(const Key('poke_done_7')), findsOneWidget);
        expect(find.byKey(const Key('poke_back_7')), findsNothing);
      });
    });

    testWidgets('paging asks offset=items.length', (t) async {
      final queries = <Map<String, String>>[];
      pokesFetcher = (p, q) async {
        queries.add(q);
        return queries.length == 1
            ? okList([pokeRow(1), pokeRow(2)], hasMore: 1)
            : okList([pokeRow(3)]);
      };
      await mockNetworkImagesFor(() async {
        await t.pumpWidget(const MaterialApp(home: PokesScreen()));
        await t.pumpAndSettle();
        await t.tap(find.byKey(const Key('pokes_more')));
        await t.pumpAndSettle();
        expect(queries.first['offset'], '0');
        expect(queries.last['offset'], '2');
        expect(find.byKey(const Key('poke_row_3')), findsOneWidget);
        expect(find.byKey(const Key('pokes_more')), findsNothing);
      });
    });

    testWidgets('pokes_enabled=0 shows the off state, no rows', (t) async {
      pokesFetcher = (p, q) async => okList([pokeRow(7)], enabled: 0);
      await mockNetworkImagesFor(() async {
        await t.pumpWidget(const MaterialApp(home: PokesScreen()));
        await t.pumpAndSettle();
        expect(find.byKey(const Key('pokes_off')), findsOneWidget);
        expect(find.byKey(const Key('poke_row_7')), findsNothing);
      });
    });

    testWidgets('unknown outcome keeps the event id for an explicit retry; definitive answer ends the action',
        (t) async {
      final ids = <String>[];
      var fail = true;
      pokesFetcher = (p, q) async => okList([pokeRow(7)]);
      poker = (p, body) async {
        ids.add('${body['event_id']}');
        if (fail) throw Exception('offline');
        return {
          'statusCode': 400,
          'body': {'status': 'error', 'message': 'You have already poked this user before!'}
        };
      };
      await mockNetworkImagesFor(() async {
        await t.pumpWidget(const MaterialApp(home: PokesScreen()));
        await t.pumpAndSettle();
        await t.tap(find.byKey(const Key('poke_back_7')));
        await t.pumpAndSettle();
        // unknown outcome: retry with the SAME id
        await t.tap(find.byKey(const Key('poke_back_7')));
        await t.pumpAndSettle();
        expect(ids.length, 2);
        expect(ids[0], ids[1]);
        // definitive 400: message shown, and the next tap is a NEW action
        fail = false;
        await t.tap(find.byKey(const Key('poke_back_7')));
        await t.pump();
        await t.pump(const Duration(seconds: 5));
        expect(find.text('You have already poked this user before!'),
            findsOneWidget);
        await t.tap(find.byKey(const Key('poke_back_7')));
        await t.pump();
        expect(ids.length, 4);
        expect(ids[3], isNot(ids[2]));
        // flush snackbar timers
        await t.pump(const Duration(seconds: 11));
      });
    });
  });

  group('profile poke entries', () {
    Future<void> pumpProfile(WidgetTester t, Map<String, dynamic> profile,
        {required bool pokesOn}) async {
      t.view.physicalSize = const Size(1200, 3000);
      t.view.devicePixelRatio = 3;
      addTearDown(t.view.reset);
      await t.pumpWidget(ProviderScope(
        key: UniqueKey(),
        overrides: [
          profileProvider.overrideWith((ref, u) async =>
              {'profile': profile, 'posts': [], 'has_more': false}),
          pokesEnabledProvider.overrideWith((ref) async => pokesOn),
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

    testWidgets('flag on: poke button on another profile sends and locks to Poked; flag off: hidden',
        (t) async {
      final posts = <Map<String, dynamic>>[];
      poker = (p, body) async {
        posts.add(body);
        return {
          'statusCode': 200,
          'body': {
            'status': 'success',
            'data': {'to_user_id': 9, 'poked': true}
          }
        };
      };
      await mockNetworkImagesFor(() async {
        await pumpProfile(t, other, pokesOn: true);
        expect(find.byKey(const ValueKey('profile-poke')), findsOneWidget);
        await t.tap(find.byKey(const ValueKey('profile-poke')));
        await t.pumpAndSettle();
        expect(posts.single['user_id'], '9');
        expect(_eventIdRe.hasMatch('${posts.single['event_id']}'), true);
        expect(find.text('Poked'), findsOneWidget);
        // disabled now: tapping again sends nothing
        await t.tap(find.byKey(const ValueKey('profile-poke')), warnIfMissed: false);
        await t.pumpAndSettle();
        expect(posts.length, 1);
      });
    });

    testWidgets('flag off: no poke button on profiles', (t) async {
      await mockNetworkImagesFor(() async {
        await pumpProfile(t, other, pokesOn: false);
        expect(find.byKey(const ValueKey('profile-poke')), findsNothing);
      });
    });

    testWidgets('own profile: Pokes entry opens the pokes list', (t) async {
      pokesFetcher = (p, q) async => okList([pokeRow(7)]);
      const me = {
        'user_id': 1,
        'user_name': 'x',
        'is_me': true,
        'editable': <String, dynamic>{},
      };
      await mockNetworkImagesFor(() async {
        await pumpProfile(t, me, pokesOn: true);
        expect(find.byKey(const ValueKey('profile-pokes')), findsOneWidget);
        expect(find.byKey(const ValueKey('profile-poke')), findsNothing);
        await t.tap(find.byKey(const ValueKey('profile-pokes')));
        await t.pumpAndSettle();
        expect(find.byKey(const Key('poke_row_7')), findsOneWidget);
      });
    });
  });
}
