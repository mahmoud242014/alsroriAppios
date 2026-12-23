import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/screens/feed/watch_screen.dart';
import 'package:alsrori_app/widgets/watch_card.dart';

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
  /* a video card is tall: give the list a phone-height surface so the paging row is laid out */
  t.view.physicalSize = const Size(900, 2600);
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.reset);
  await t.pumpWidget(ProviderScope(child: MaterialApp(home: const WatchScreen())));
  for (var i = 0; i < 40 && find.byType(WatchCard).evaluate().isEmpty; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await t.pump(const Duration(milliseconds: 40));
  }
  await t.pump(const Duration(milliseconds: 60));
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
    expect(find.byType(WatchCard), findsOneWidget);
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
    expect(find.byType(WatchCard), findsNothing);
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

  testWidgets('a card draws the video picture, a play button and its real length', (t) async {
    watchRequest = (q) async => {
          'statusCode': 200,
          'body': {
            'status': 'success',
            'data': {
              'categories': const [],
              'posts': [
                {
                  'post_id': '777',
                  'post_type': 'video',
                  'text_plain': 'مراجعة سريعة',
                  'post_author_name': 'محمود',
                  'views': 240,
                  'comments': 3,
                  'rating': 0,
                  'reel': {
                    'thumbnail': 'https://cdn.example/t.jpg',
                    'source_480p': 'https://cdn.example/v.mp4',
                  },
                }
              ],
              'count': 1,
            },
            'has_more': false,
          }
        };
    final asked = <String>[];
    WatchCard.durationReader = (url) async {
      asked.add(url);
      return '0:42';
    };
    WatchCard.debugThumbBuilder = (url) => const SizedBox(key: ValueKey('watch_thumb'));
    await _pump(t);
    await t.pump(const Duration(milliseconds: 60));
    expect(find.byKey(const ValueKey('watch_thumb')), findsOneWidget);
    expect(find.byIcon(Icons.play_arrow_rounded), findsOneWidget);
    expect(asked, ['https://cdn.example/v.mp4'], reason: 'the length is read off the post video');
    expect(find.text('0:42'), findsOneWidget);
  });

  testWidgets('the stats line carries views and comments, and nothing stray', (t) async {
    watchRequest = (q) async => {
          'statusCode': 200,
          'body': {
            'status': 'success',
            'data': {
              'categories': const [],
              'posts': [
                {
                  'post_id': '778',
                  'post_type': 'video',
                  'text_plain': 'قهوة',
                  'post_author_name': 'سارة',
                  'views': 240,
                  'comments': 3,
                  'rating': 0,
                  'reactions_total_count': 0,
                }
              ],
              'count': 1,
            },
            'has_more': false,
          }
        };
    await _pump(t);
    expect(find.textContaining('240'), findsOneWidget);
    expect(find.textContaining('3 '), findsOneWidget);
    expect(find.text('0'), findsNothing, reason: 'no lone number off to the side');
  });

  testWidgets('a post that carries its own length is not downloaded to learn it', (t) async {
    watchRequest = (q) async => {
          'statusCode': 200,
          'body': {
            'status': 'success',
            'data': {
              'categories': const [],
              'posts': [
                {
                  'post_id': '779',
                  'post_type': 'video',
                  'text_plain': 'خبر',
                  'post_author_name': 'محمود',
                  'video': {
                    'video_id': 25,
                    'thumbnail': 'https://cdn.example/t.jpg',
                    'video_duration': 42,
                    'source_480p': 'https://cdn.example/v.mp4',
                  },
                }
              ],
              'count': 1,
            },
            'has_more': false,
          }
        };
    var reads = 0;
    WatchCard.durationReader = (url) async {
      reads++;
      return '9:99';
    };
    WatchCard.debugThumbBuilder = (url) => const SizedBox();
    await _pump(t);
    await t.pump(const Duration(milliseconds: 60));
    expect(find.text('0:42'), findsOneWidget);
    expect(reads, 0, reason: 'the post said how long it is; the file is the fallback only');
  });
}
