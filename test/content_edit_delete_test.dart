import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/screens/feed/blog_write_screen.dart';
import 'package:alsrori_app/screens/feed/funding_write_screen.dart';
import 'package:alsrori_app/screens/feed/offer_write_screen.dart';

/// Editing what the viewer already published. The site keeps the value of every field the app
/// leaves out, so the point of each test here is what the body does NOT carry: an untouched field
/// is never re-sent, and an untouched form sends nothing at all.
void main() {
  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_mock'),
      (call) async => Directory.systemTemp.createTempSync().path,
    );
    SharedPreferences.setMockInitialValues({});
    FundingWriteScreen.coverUploader = () async => 'files/2026/12/cover.jpg';
    OfferWriteScreen.photoUploader = () async => 'files/2026/12/offer.jpg';
  });

  tearDown(() {
    FundingWriteScreen.coverUploader = null;
    OfferWriteScreen.photoUploader = null;
  });

  Future<(List<String>, List<Map<String, dynamic>>)> _run(
      WidgetTester t, Widget screen, Future<void> Function() drive) async {
    final paths = <String>[];
    final bodies = <Map<String, dynamic>>[];
    final client = MockClient((r) async {
      paths.add(r.url.path);
      bodies.add(Map<String, dynamic>.from(jsonDecode(r.body) as Map));
      return http.Response(jsonEncode({'status': 'success', 'message': 'ok', 'data': {'post_id': '581'}}), 200);
    });
    await http.runWithClient(() async {
      await t.binding.setSurfaceSize(const Size(420, 1800));
      await t.pumpWidget(MaterialApp(home: screen));
      await t.pumpAndSettle();
      await drive();
      await t.pumpAndSettle(const Duration(milliseconds: 100), EnginePhase.sendSemanticsUpdate,
          const Duration(seconds: 5));
    }, () => client);
    return (paths, bodies);
  }

  testWidgets('a blog edit sends the id and only the field that changed', (t) async {
    final screen = BlogWriteScreen(
      categories: const [
        {'id': '3', 'name': 'تقنية'},
        {'id': '5', 'name': 'رياضة'},
      ],
      postId: '581',
      existing: const {'post_title': 'عنوان قديم', 'post_text': 'نص المقال القديم', 'post_category': '3'},
    );
    final (paths, bodies) = await _run(t, screen, () async {
      expect(find.text('عنوان قديم'), findsOneWidget, reason: 'the form opens on the article it edits');
      await t.enterText(find.byKey(const ValueKey('bw-title')), 'عنوان جديد');
      await t.ensureVisible(find.byKey(const ValueKey('bw-submit')));
      await t.tap(find.byKey(const ValueKey('bw-submit')));
    });

    expect(paths.single, endsWith('/apis/php/feed/blog/edit'));
    expect(bodies.single['id'], '581');
    expect(bodies.single['title'], 'عنوان جديد');
    expect(bodies.single.containsKey('text'), isFalse, reason: 'the text was never touched');
    expect(bodies.single.containsKey('category'), isFalse, reason: 'the category was never touched');
  });

  testWidgets('an article opens as readable text, keeps its category, and saves as plain text', (t) async {
    final screen = BlogWriteScreen(
      categories: const [
        {'id': '3', 'name': 'تقنية'},
      ],
      postId: '584',
      existing: const {
        'post_type': 'article',
        'blog': {
          'article_id': '8',
          'post_id': '584',
          'title': 'عنوان المقال',
          'text': '<p>الفقرة الأولى</p><p>الفقرة الثانية</p>',
          'text_snippet': 'الفقرة الأولى',
          'category_id': '9',
          'category_name': 'فن',
        },
      },
    );
    final (paths, bodies) = await _run(t, screen, () async {
      /* the stored HTML opens as its own readable text, whole and not the cut snippet */
      expect(find.text('الفقرة الأولى\nالفقرة الثانية'), findsOneWidget);
      /* the article's own category is offered even though the site's list does not carry it */
      expect(find.text('فن'), findsOneWidget);
      await t.enterText(find.byKey(const ValueKey('bw-text')), 'الفقرة الأولى\nالفقرة الثانية\nفقرة جديدة');
      await t.ensureVisible(find.byKey(const ValueKey('bw-submit')));
      await t.tap(find.byKey(const ValueKey('bw-submit')));
    });

    expect(paths.single, endsWith('/apis/php/feed/blog/edit'));
    expect(bodies.single['id'], '584');
    expect(bodies.single['text'], 'الفقرة الأولى\nالفقرة الثانية\nفقرة جديدة');
    expect(bodies.single['format'], 'text');
    expect(bodies.single.containsKey('category'), isFalse, reason: 'the category was never touched');
    expect(bodies.single.containsKey('title'), isFalse);
  });

  testWidgets('a blog edit with nothing changed sends nothing', (t) async {
    final screen = BlogWriteScreen(
      categories: const [
        {'id': '3', 'name': 'تقنية'},
      ],
      postId: '581',
      existing: const {'post_title': 'عنوان قديم', 'post_text': 'نص المقال القديم', 'post_category': '3'},
    );
    final (paths, _) = await _run(t, screen, () async {
      await t.ensureVisible(find.byKey(const ValueKey('bw-submit')));
      await t.tap(find.byKey(const ValueKey('bw-submit')));
    });

    expect(paths, isEmpty);
    expect(find.text('Nothing changed'), findsOneWidget);
  });

  testWidgets('a funding edit sends the id and the amount only', (t) async {
    final screen = FundingWriteScreen(
      postId: '9001',
      existing: const {
        'title': 'مساعدة في علاج',
        'amount': '500',
        'description': 'محتاج مساعدة في مصاريف العلاج، وأي مبلغ بيفرق معايا جدًا في الفترة دي.',
        'cover': 'files/2026/12/cover.jpg',
      },
    );
    final (paths, bodies) = await _run(t, screen, () async {
      await t.enterText(find.byKey(const ValueKey('fw-amount')), '750');
      await t.ensureVisible(find.byKey(const ValueKey('fw-submit')));
      await t.tap(find.byKey(const ValueKey('fw-submit')));
    });

    expect(paths.single, endsWith('/apis/php/feed/funding/edit'));
    expect(bodies.single['id'], '9001');
    expect(bodies.single['amount'], '750');
    expect(bodies.single.containsKey('title'), isFalse);
    expect(bodies.single.containsKey('description'), isFalse);
  });

  testWidgets('an offer edit sends the id and the field that changed', (t) async {
    final screen = OfferWriteScreen(
      postId: '77',
      existing: const {
        'title': 'خصم الصيف',
        'category': '5',
        'discount_type': 'discount_percent',
        'discount_percent': '10',
        'description': 'خصم على كل المنتجات في الفرع الرئيسي خلال شهر الصيف كله.',
        'price': '100',
      },
    );
    final (paths, bodies) = await _run(t, screen, () async {
      await t.enterText(find.byKey(const ValueKey('ow-percent')), '20');
      await t.ensureVisible(find.byKey(const ValueKey('ow-submit')));
      await t.tap(find.byKey(const ValueKey('ow-submit')));
    });

    expect(paths.single, endsWith('/apis/php/feed/offer/edit'));
    expect(bodies.single['id'], '77');
    expect(bodies.single['discount_percent'], '20');
    expect(bodies.single.containsKey('title'), isFalse);
    expect(bodies.single.containsKey('category'), isFalse);
  });
}
