import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/screens/feed/groups_screen.dart';
import 'package:alsrori_app/utilities/groups_api.dart';

Map<String, dynamic> wrap(Object? data) => {
      'statusCode': 200,
      'body': {'status': 'success', 'data': data}
    };

void main() {
  tearDown(() {
    GroupsApi.get = (p, q) => throw StateError('no request expected');
  });

  testWidgets('the list draws the site rows', (t) async {
    GroupsApi.get = (p, q) async {
      expect(p, 'groups/list');
      expect(q['view'], 'suggested');
      return wrap({
        'groups': [
          {'group_id': '5', 'group_name': 'alsrori', 'group_title': 'مجموعة السروي', 'group_members': 12, 'group_privacy': 'open'},
        ],
        'paging': {'page': 0, 'has_more': false},
      });
    };
    await t.pumpWidget(const MaterialApp(home: GroupsScreen()));
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    expect(find.byKey(const ValueKey('groups_list')), findsOneWidget);
    expect(find.text('مجموعة السروي'), findsOneWidget);
    expect(find.byKey(const ValueKey('group_row_5')), findsOneWidget);
    /* join is switched off until the site's membership fault is closed: the row is a way in, not a
       button that claims a membership the site does not hold */
    expect(find.byKey(const ValueKey('group_join_5')), findsNothing);
  });

  testWidgets('no groups yet says something useful instead of a blank page', (t) async {
    GroupsApi.get = (p, q) async => wrap({'groups': [], 'paging': {'page': 0, 'has_more': false}});
    await t.pumpWidget(const MaterialApp(home: GroupsScreen()));
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    expect(find.byKey(const ValueKey('groups_empty')), findsOneWidget);
  });
}
