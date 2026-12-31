import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/screens/feed/blogs_screen.dart';

/// The blogs screen reads the site's own rows and says the site's own refusal. Nothing is invented:
/// a row is drawn from the fields the site sends, and a refused read shows the server's message.
void main() {
  Map<String, dynamic> ok(List<Map<String, dynamic>> rows) =>
      {'statusCode': 200, 'body': {'status': 'success', 'data': rows}};

  setUp(() {
    blogModulesApi = () async => {'statusCode': 200, 'body': {'data': <String, dynamic>{}}};
    blogExploreApi = () async => ok([
          {'post_id': '691', 'post_type': 'article', 'page_name': '', 'user_id': '194',
           'time': '2026-12-30 20:03:35',
           'blog': {'title': 'Exploring the App', 'text': '&lt;p&gt;Testing article creation.&lt;/p&gt;'}},
        ]);
  });

  testWidgets('an article row is drawn from the site\'s fields', (t) async {
    blogsListApi = () async => ok([
          {
            'post_id': '738',
            'post_title': 'Test Page Article',
            'text_snippet': '<p>نص المقال</p>',
            'page_name': 'Page Notify Test',
            'page_id': '13',
            'user_type': 'page',
            'time_text': 'منذ 5 دقائق',
          }
        ]);
    await t.pumpWidget(const ProviderScope(child: MaterialApp(home: BlogsScreen())));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('blog_738')), findsOneWidget);
    expect(find.text('Test Page Article'), findsOneWidget);
    expect(find.textContaining('Page Notify Test'), findsWidgets);
  });

  testWidgets('the discover tab lists every public article', (t) async {
    blogsListApi = () async => ok(const []);
    await t.pumpWidget(const ProviderScope(child: MaterialApp(home: BlogsScreen())));
    await t.pumpAndSettle();
    await t.tap(find.text('Discover'));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('blog_691')), findsOneWidget);
    expect(find.text('Exploring the App'), findsOneWidget);
  });

  testWidgets('a refused read shows the site\'s own sentence', (t) async {
    blogsListApi = () async => {
          'statusCode': 403,
          'body': {'status': 'error', 'message': 'الصفحة ليست ملكك'}
        };
    await t.pumpWidget(const ProviderScope(child: MaterialApp(home: BlogsScreen())));
    await t.pumpAndSettle();
    expect(find.text('الصفحة ليست ملكك'), findsOneWidget);
  });

  test('a real row: title inside the blog block, text and time beside it', () {
    final rows = BlogRow.list({
      'data': [
        {
          'post_id': '743',
          'post_type': 'article',
          'user_type': 'page',
          'page_id': '13',
          'page_name': 'Page Notify Test',
          'page_picture': '',
          'text_plain': 'سطر أول\nسطر تاني',
          'time': '2026-12-31 13:26:14',
          'blog': {'title': 'عنوان المقال'},
        }
      ]
    });
    expect(rows.single.id, '743');
    expect(rows.single.title, 'عنوان المقال');
    expect(rows.single.text, 'سطر أول\nسطر تاني');
    expect(rows.single.author, 'Page Notify Test');
    expect(rows.single.time, '2026-12-31 13:26:14');
  });

  test('rows without a title still have an id and readable text', () {
    final rows = BlogRow.list({
      'data': [
        {'post_id': '1', 'text': '<b>مرحبا</b><br>بالعالم', 'user_name': 'A'}
      ]
    });
    expect(rows.single.id, '1');
    expect(rows.single.title, isEmpty);
    expect(rows.single.text, 'مرحبا\nبالعالم');
  });
}
