import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/screens/feed/space_screen.dart';

/// A group page reads the site's groups routes: the header from groups/get, the wall from
/// feed/posts with group_id. Pages and events keep feed/space.
Map<String, dynamic> wrap(Object? data) => {
      'statusCode': 200,
      'body': {'status': 'success', 'data': data}
    };

void main() {
  tearDown(() {
    debugGroupReader = null;
    debugSpaceLoader = null;
  });

  testWidgets('a group reads its header and its wall from the groups routes', (t) async {
    final asked = <String>[];
    debugGroupReader = (path, query) async {
      asked.add('$path:${query['group_id']}');
      if (path == 'groups/get') {
        return wrap({
          'group': {
            'group_id': '5',
            'group_name': 'alsrori',
            'group_title': 'مجموعة السروي',
            'group_picture': '',
            'group_members': 12,
            'group_privacy': 'open',
            'i_joined': true,
          }
        });
      }
      return wrap({
        'posts': [
          {'post_id': '77', 'text_plain': 'أول منشور في المجموعة', 'post_author_name': 'محمود'},
        ],
        'has_more': false,
        'is_admin': false,
        'pending': 0,
      });
    };

    await t.pumpWidget(const ProviderScope(
      child: MaterialApp(home: SpaceScreen(type: 'group', id: '5')),
    ));
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));

    expect(asked, contains('groups/get:5'));
    expect(asked, contains('feed/posts:5'));
    /* the title sits in the app bar and in the header, as the screen draws every space */
    expect(find.text('مجموعة السروي'), findsWidgets);
    expect(find.textContaining('أول منشور في المجموعة', findRichText: true), findsWidgets);
  });
}
