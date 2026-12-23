import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/screens/feed/watch_screen.dart';
import 'package:alsrori_app/widgets/post_card.dart';

/// Watch reads one route and draws what it sent: discover first then friends is the server's order,
/// the categories are chips, and a category asks the route again with its id.
Map<String, dynamic> _answer({String category = '', bool more = false, int posts = 1}) => {
      'statusCode': 200,
      'body': {
        'status': 'success',
        'data': {
          'categories': [
            {'category_id': 1, 'category_name': 'عام'},
            {'category_id': 2, 'category_name': 'رياضة'},
          ],
          'category': category.isEmpty ? null : {'category_id': category},
          'posts': [
            for (var i = 0; i < posts; i++)
              {
                'post_id': '${100 + i}',
                'post_type': 'video',
                'text_plain': 'فيديو $i',
                'post_author_name': 'محمود',
              }
          ],
          'count': posts,
        },
        'has_more': more,
      }
    };

Future<void> _pump(WidgetTester t) async {
  await t.pumpWidget(ProviderScope(child: MaterialApp(home: const WatchScreen())));
  for (var i = 0; i < 40 && find.byType(PostCard).evaluate().isEmpty; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await t.pump(const Duration(milliseconds: 40));
  }
}

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({'x-lang': 'ar'});
    await EasyLocalization.ensureInitialized();
  });

  testWidgets('the posts and the categories come from the one call', (t) async {
    final calls = <Map<String, String>>[];
    watchRequest = (q) async {
      calls.add(q);
      return _answer();
    };
    await _pump(t);
    expect(find.byType(PostCard), findsOneWidget);
    expect(find.byKey(const ValueKey('watch_cat_1')), findsOneWidget);
    expect(find.byKey(const ValueKey('watch_cat_2')), findsOneWidget);
    expect(find.byKey(const ValueKey('watch_cat_all')), findsOneWidget);
    expect(calls.single.containsKey('category_id'), isFalse, reason: 'the first call is everything');
  });

  testWidgets('picking a category asks the route again with its id', (t) async {
    final calls = <Map<String, String>>[];
    watchRequest = (q) async {
      calls.add(q);
      return _answer(category: q['category_id'] ?? '');
    };
    await _pump(t);
    await t.tap(find.byKey(const ValueKey('watch_cat_2')));
    for (var i = 0; i < 20 && calls.length < 2; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await t.pump(const Duration(milliseconds: 40));
    }
    expect(calls.length, 2);
    expect(calls.last['category_id'], '2');
  });

  testWidgets('show more pages with an offset', (t) async {
    final calls = <Map<String, String>>[];
    watchRequest = (q) async {
      calls.add(q);
      return _answer(more: calls.length == 1);
    };
    await _pump(t);
    expect(find.byKey(const ValueKey('watch_more')), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('watch_more')));
    for (var i = 0; i < 20 && calls.length < 2; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await t.pump(const Duration(milliseconds: 40));
    }
    expect(calls.last['offset'], '1', reason: 'one post was already on screen');
  });

  testWidgets('watch closed by the site says so instead of an empty list', (t) async {
    watchRequest = (q) async => {
          'statusCode': 403,
          'body': {'status': 'error', 'message': 'المشاهدة مقفولة||WATCH_DISABLED'}
        };
    await t.pumpWidget(ProviderScope(child: MaterialApp(home: const WatchScreen())));
    for (var i = 0; i < 40 && find.byKey(const ValueKey('watch_error')).evaluate().isEmpty; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await t.pump(const Duration(milliseconds: 40));
    }
    expect(find.byKey(const ValueKey('watch_error')), findsOneWidget);
    expect(find.byType(PostCard), findsNothing);
  });

  testWidgets('a category that is gone drops back to all and says so', (t) async {
    var first = true;
    watchRequest = (q) async {
      if (first) {
        first = false;
        return _answer();
      }
      return {
        'statusCode': 404,
        'body': {'status': 'error', 'message': 'مش موجود||CATEGORY_NOT_FOUND'}
      };
    };
    await _pump(t);
    await t.tap(find.byKey(const ValueKey('watch_cat_2')));
    for (var i = 0; i < 30 && find.byKey(const ValueKey('watch_error')).evaluate().isEmpty; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await t.pump(const Duration(milliseconds: 40));
    }
    expect(find.byKey(const ValueKey('watch_error')), findsOneWidget);
    final all = t.widget<ChoiceChip>(find.byKey(const ValueKey('watch_cat_all')));
    expect(all.selected, isTrue, reason: 'the filter falls back to everything');
  });
}
