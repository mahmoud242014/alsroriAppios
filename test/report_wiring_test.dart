import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:network_image_mock/network_image_mock.dart';

import 'package:alsrori_app/modals/report_modal.dart';
import 'package:alsrori_app/screens/feed/feed_screen.dart';
import 'package:alsrori_app/screens/feed/forums_screen.dart';
import 'package:alsrori_app/screens/feed/space_screen.dart';

Map<String, dynamic> _ok(Map d) => {
      'statusCode': 200,
      'body': {'status': 'success', 'data': d},
    };

Map<String, dynamic> _info(String title) => {
      'info': {
        'title': title,
        'picture': '',
        'cover': '',
        'count': 1,
        'can_post': false,
        'can_manage': false,
        'joined': false,
      },
      'posts': const [],
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    reportApi = (endpoint, {method = 'GET', body, queryParameters}) async {
      if (endpoint == 'app/categories') {
        return {
          'statusCode': 200,
          'body': {
            'data': [
              {'category_id': '7', 'category_name': 'Spam'},
            ],
          },
        };
      }
      return {
        'statusCode': 200,
        'body': {'status': 'success', 'message': 'ok'},
      };
    };
  });

  tearDown(() {
    debugForumsApi = null;
    debugSpaceLoader = null;
    reportApi = (e, {method = 'GET', body, queryParameters}) =>
        throw StateError('reportApi must be stubbed in tests');
  });

  testWidgets('feed post menu opens the report sheet for that post', (t) async {
    await mockNetworkImagesFor(() async {
      await t.pumpWidget(ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: PostCard(post: {
              'post_id': '19',
              'post_type': 'text',
              'privacy': 'public',
              'time': DateTime.now().toUtc().subtract(const Duration(hours: 3)).toString().split('.').first,
              'text_plain': 'post to report',
              'post_author_name': 'Someone Else',
              'post_author_picture': 'https://example.com/a.jpg',
              'post_author_verified': '0',
              'reactions_total_count': 0,
              'comments': '0',
              'shares': '0',
              'photos': const [],
            }),
          ),
        ),
      ));
      await t.pump();
      await t.pump(const Duration(milliseconds: 200));

      await t.tap(find.byKey(const Key('post_menu')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('post_report')), findsOneWidget);

      await t.tap(find.byKey(const Key('post_report')));
      await t.pumpAndSettle();

      final modal = t.widget<ReportContentModal>(find.byType(ReportContentModal));
      expect(modal.id, '19');
      expect(modal.handle, 'post');
    });
  });

  for (final type in ['page', 'group', 'event']) {
    testWidgets('$type header reports with its own handle', (t) async {
      debugSpaceLoader = (ty, id) async => _ok(_info('Space'));

      await mockNetworkImagesFor(() async {
        await t.pumpWidget(ProviderScope(
          child: MaterialApp(home: SpaceScreen(type: type, id: '8')),
        ));
        await t.pump();
        await t.pump(const Duration(milliseconds: 200));

        await t.tap(find.byKey(const Key('space_menu')));
        await t.pumpAndSettle();
        expect(find.byKey(const Key('space_report')), findsOneWidget);

        await t.tap(find.byKey(const Key('space_report')));
        await t.pumpAndSettle();

        final modal = t.widget<ReportContentModal>(find.byType(ReportContentModal));
        expect(modal.id, '8');
        expect(modal.handle, type);
      });
    });
  }

  testWidgets('a thread by someone else offers report', (t) async {
    debugForumsApi = (endpoint, query) async {
      if (query != null && query.containsKey('forum_id')) {
        return _ok({
          'forum': {'forum_id': '3', 'forum_name': 'General'},
          'threads': [
            {
              'thread_id': '7',
              'title': 'Thread by other',
              'snippet': 'hi',
              'author_name': 'Other',
              'author_id': '999',
              'replies': '1',
              'views': '2',
            },
          ],
          'has_more': false,
        });
      }
      return _ok({'replies': const [], 'has_more': false});
    };

    await mockNetworkImagesFor(() async {
      await t.pumpWidget(const ProviderScope(
        child: MaterialApp(home: ForumScreen(forumId: '3', title: 'General')),
      ));
      await t.pump();
      await t.pump(const Duration(milliseconds: 200));

      final menu = find.byKey(const ValueKey('forum-report-menu-thread_id-7'));
      expect(menu, findsOneWidget);
      await t.tap(menu);
      await t.pumpAndSettle();

      await t.tap(find.byKey(const ValueKey('forum-report-thread_id-7')));
      await t.pumpAndSettle();

      final modal = t.widget<ReportContentModal>(find.byType(ReportContentModal));
      expect(modal.id, '7');
      expect(modal.handle, 'forum_thread');
    });
  });
}
