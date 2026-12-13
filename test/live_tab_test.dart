import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/screens/feed/live_tab.dart';
import 'package:alsrori_app/utilities/live_api.dart';

Map<String, dynamic> wrap(Object? data) => {
      'statusCode': 200,
      'body': {'status': 'success', 'data': data, 'timestamp': 1}
    };

Map<String, dynamic> sections() => {
      'live_now': [
        {'post_id': '1', 'title': 'ليلة', 'host_name': 'Mahmoud', 'viewers': 42, 'category_id': '3', 'host_verified': 1},
        {'post_id': '2', 'title': 'Another', 'host_name': 'Sara', 'viewers': 7, 'category_id': '4'},
      ],
      'top': [
        {'post_id': '3', 'title': 'Top room', 'host_name': 'Ali', 'viewers': 500, 'category_id': '3'},
      ],
      'following': [
        {'post_id': '4', 'title': 'Friend room', 'host_name': 'Nour', 'viewers': 12},
      ],
      'categories': [
        {'category_id': '3', 'name': 'ألعاب', 'count': 2},
        {'category_id': '4', 'name': 'موسيقى'},
      ],
      'total': 4,
    };

Widget wrapWidget(Widget child) => MaterialApp(home: Scaffold(body: child));

void main() {
  tearDown(() {
    liveGet = (p, q) => throw StateError('no request expected');
  });

  Future<void> pumpTab(WidgetTester t, {VoidCallback? onGoLive}) async {
    await t.pumpWidget(wrapWidget(LiveTab(onGoLive: onGoLive)));
    await t.pump();
    await t.pump(const Duration(milliseconds: 50));
  }

  testWidgets('the tab is divided the way the site is: hero, three tabs, chips, cards', (t) async {
    liveGet = (path, query) async => wrap(sections());
    await pumpTab(t);

    /* the hero carries the way to start one, not a floating button over the dock */
    expect(find.byKey(const ValueKey('live_go_live')), findsOneWidget);
    /* three tabs, in the site's order, each with its count */
    expect(find.byKey(const ValueKey('live_rail_now')), findsOneWidget);
    expect(find.byKey(const ValueKey('live_rail_top')), findsOneWidget);
    expect(find.byKey(const ValueKey('live_rail_following')), findsOneWidget);
    /* the first tab is live now: its two rooms, and nothing from the other rails */
    expect(find.byKey(const ValueKey('live_card_1')), findsOneWidget);
    expect(find.byKey(const ValueKey('live_card_2')), findsOneWidget);
    expect(find.byKey(const ValueKey('live_card_3'), skipOffstage: false), findsNothing);
    expect(find.byKey(const ValueKey('live_card_4'), skipOffstage: false), findsNothing);
    /* the chips, with the category's own count when the site sends one */
    expect(find.byKey(const ValueKey('live_chip_3')), findsOneWidget);
    expect(find.text('ألعاب 2'), findsOneWidget);
    expect(find.text('42'), findsOneWidget);
  });

  testWidgets('each tab shows its own rail', (t) async {
    liveGet = (path, query) async => wrap(sections());
    await pumpTab(t);

    await t.tap(find.byKey(const ValueKey('live_rail_top')));
    await t.pump();
    expect(find.byKey(const ValueKey('live_card_3')), findsOneWidget);
    expect(find.byKey(const ValueKey('live_card_1')), findsNothing);

    await t.tap(find.byKey(const ValueKey('live_rail_following')));
    await t.pump();
    expect(find.byKey(const ValueKey('live_card_4')), findsOneWidget);
    expect(find.byKey(const ValueKey('live_card_3')), findsNothing);
  });

  testWidgets('a category chip narrows the tab it is on', (t) async {
    liveGet = (path, query) async => wrap(sections());
    await pumpTab(t);

    await t.tap(find.byKey(const ValueKey('live_chip_4')));
    await t.pump();
    expect(find.byKey(const ValueKey('live_card_2')), findsOneWidget);
    expect(find.byKey(const ValueKey('live_card_1')), findsNothing);
  });

  testWidgets('an empty live list is its own state, and offers to start one', (t) async {
    liveGet = (path, query) async => wrap({
          'live_now': [],
          'top': [],
          'following': [],
          'categories': [],
          'total': 0
        });
    var started = 0;
    await pumpTab(t, onGoLive: () => started++);
    expect(find.byKey(const ValueKey('live_empty')), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('live_start_first')));
    expect(started, 1, reason: 'the empty state is where a person decides to broadcast');
  });

  testWidgets('the following tab has the site words for nobody followed being live', (t) async {
    liveGet = (path, query) async => wrap({
          'live_now': [],
          'top': [],
          'following': [],
          'categories': [],
          'total': 0
        });
    await pumpTab(t);
    await t.tap(find.byKey(const ValueKey('live_rail_following')));
    await t.pump();
    expect(find.text('No one you follow is live right now.'), findsOneWidget);
    expect(find.byKey(const ValueKey('live_start_first')), findsNothing);
  });

  testWidgets('a failed first read offers a retry, and a failed refresh keeps the cards', (t) async {
    var calls = 0;
    liveGet = (path, query) async {
      calls += 1;
      if (calls == 1) return {'statusCode': 500, 'body': {}};
      return wrap(sections());
    };
    await pumpTab(t);
    expect(find.byKey(const ValueKey('live_retry')), findsOneWidget);

    await t.tap(find.byKey(const ValueKey('live_retry')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 50));
    expect(find.byKey(const ValueKey('live_card_1')), findsOneWidget);

    // a later refresh fails: the cards stay, nothing blanks
    liveGet = (path, query) async => {'statusCode': 500, 'body': {}};
    await t.pump(const Duration(seconds: 16));
    await t.pump(const Duration(milliseconds: 50));
    expect(find.byKey(const ValueKey('live_card_1')), findsOneWidget);
  });
}
