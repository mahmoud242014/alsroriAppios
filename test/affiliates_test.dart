import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:alsrori_app/screens/feed/affiliates_screen.dart';

Map<String, dynamic> page(List<Map> people, {bool more = false, String type = 'registration', String pt = 'fixed'}) => {
      'statusCode': 200,
      'body': {
        'data': {
          'link': 'https://x.test/?ref=sara',
          'balance': 12.5,
          'balance_formatted': 'E12.50',
          'type': type,
          'payment_type': pt,
          'levels': [
            {'level': 1, 'per_user': 1.0, 'per_user_formatted': 'E1.00', 'percentage': 10.0},
            {'level': 2, 'per_user': 0.5, 'per_user_formatted': 'E0.50', 'percentage': 5.0},
          ],
          'affiliates': people,
        },
        'has_more': more
      }
    };
Map u(int id) => {'user_id': id, 'user_name': 'u$id', 'user_firstname': 'First$id', 'user_lastname': 'Last', 'user_picture': null};

void main() {
  Future<void> pump(WidgetTester t) async {
    t.view.physicalSize = const Size(800, 2400);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(const MaterialApp(home: AffiliatesScreen()));
    await t.pumpAndSettle();
  }

  testWidgets('shows link, balance, rules and people; no money action exists', (t) async {
    affiliatesFetcher = (o) async => page([u(1), u(2)]);
    await pump(t);
    expect(find.text('https://x.test/?ref=sara'), findsOneWidget);
    expect(find.textContaining('12.50'), findsOneWidget);
    expect(find.textContaining('1.00'), findsOneWidget);
    expect(find.textContaining('0.50'), findsOneWidget);
    expect(find.text('First1 Last'), findsOneWidget);
    expect(find.byKey(const Key('aff_more')), findsNothing);
    expect(find.textContaining('ithdraw'), findsNothing);
  });

  testWidgets('percentage rules when paid on packages', (t) async {
    affiliatesFetcher = (o) async => page([], type: 'packages', pt: 'percentage');
    await pump(t);
    expect(find.textContaining('10.0%'), findsOneWidget);
    expect(find.byKey(const Key('aff_empty')), findsOneWidget);
  });

  testWidgets('see more asks the next page index and skips duplicates', (t) async {
    final asked = <int>[];
    affiliatesFetcher = (o) async {
      asked.add(o);
      return o == 0 ? page([u(1), u(2)], more: true) : page([u(2), u(3)]);
    };
    await pump(t);
    await t.tap(find.byKey(const Key('aff_more')));
    await t.pumpAndSettle();
    expect(asked, [0, 1]);
    expect(find.byKey(const Key('aff_2')), findsOneWidget);
    expect(find.byKey(const Key('aff_3')), findsOneWidget);
    expect(find.byKey(const Key('aff_more')), findsNothing);
  });

  testWidgets('load failure shows retry, retry recovers', (t) async {
    var n = 0;
    affiliatesFetcher = (o) async => ++n == 1 ? {'statusCode': 500, 'body': {}} : page([u(1)]);
    await pump(t);
    expect(find.byKey(const Key('aff_error')), findsOneWidget);
    await t.tap(find.byKey(const Key('aff_retry')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('aff_1')), findsOneWidget);
  });
}
