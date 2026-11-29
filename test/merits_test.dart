import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:alsrori_app/screens/feed/merits_screen.dart';

Map<String, dynamic> data({List ranking = const []}) => {
      'statusCode': 200,
      'body': {
        'data': {
          'balance': {'max': 10, 'sent': 3, 'remaining': 7, 'received': 2},
          'cycle': {'start_date': '2026-11-01', 'end_date': '2026-11-30'},
          'categories': [
            {'category_id': 3, 'category_name': 'Helpful'},
            {'category_id': 4, 'category_name': 'Kind'}
          ],
          'top_users': [
            {'category_id': 3, 'category_name': 'Helpful', 'user': {'user_id': 9, 'user_name': 'z', 'user_firstname': 'Zed', 'user_lastname': 'Q', 'user_picture': null, 'count': 4}}
          ],
          'ranking': ranking,
        }
      }
    };
Map u(int id, int n) => {'user_id': id, 'user_name': 'u$id', 'user_firstname': 'F$id', 'user_lastname': 'L', 'user_picture': null, 'count': n};

void main() {
  Future<void> pump(WidgetTester t) async {
    t.view.physicalSize = const Size(800, 2400);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(const MaterialApp(home: Scaffold(body: MeritsTab())));
    await t.pumpAndSettle();
  }

  testWidgets('balance, top users and numbered ranking; no send action', (t) async {
    meritsFetcher = (q) async => data(ranking: [u(9, 4), u(8, 2)]);
    await pump(t);
    expect(find.textContaining(': 7'), findsOneWidget);
    expect(find.textContaining(': 10'), findsOneWidget);
    expect(find.byKey(const Key('merits_top_3')), findsOneWidget);
    expect(find.text('F9 L'), findsOneWidget);
    expect(find.text('1'), findsOneWidget);
    expect(find.text('2'), findsWidgets);
    expect(find.byIcon(Icons.add), findsNothing);
  });

  testWidgets('choosing a category refetches with that category; empty state', (t) async {
    final asked = <Map<String, String>>[];
    meritsFetcher = (q) async {
      asked.add(q);
      return data();
    };
    await pump(t);
    await t.tap(find.byKey(const Key('merits_cat_4')));
    await t.pumpAndSettle();
    expect(asked, [<String, String>{}, {'category': '4'}]);
    expect(find.byKey(const Key('merits_empty')), findsOneWidget);
  });

  testWidgets('404 means the site has merits off', (t) async {
    meritsFetcher = (q) async => {'statusCode': 404, 'body': {}};
    await pump(t);
    expect(find.byKey(const Key('merits_off')), findsOneWidget);
  });

  testWidgets('failure offers retry', (t) async {
    var n = 0;
    meritsFetcher = (q) async => ++n == 1 ? {'statusCode': 500, 'body': {}} : data(ranking: [u(1, 1)]);
    await pump(t);
    expect(find.byKey(const Key('merits_error')), findsOneWidget);
    await t.tap(find.byKey(const Key('merits_retry')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('merits_rank_1')), findsOneWidget);
  });
}
