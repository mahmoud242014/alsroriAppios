import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/screens/feed/funding_write_screen.dart';
import 'package:alsrori_app/screens/feed/offer_write_screen.dart';

/// The two publish routes the site added: a funding campaign and an offer. The body carries exactly
/// the fields the route documents, the site's own refusals are shown in its words, and nothing is
/// sent when a documented limit is broken.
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

  testWidgets('a campaign is published with the fields the route documents', (t) async {
    await t.binding.setSurfaceSize(const Size(420, 1800));
    final bodies = <String>[];
    final paths = <String>[];
    final client = MockClient((r) async {
      paths.add(r.url.path);
      bodies.add(r.body);
      return http.Response(jsonEncode({'status': 'success', 'data': {'post_id': 9001}}), 200);
    });

    await http.runWithClient(() async {
      await t.pumpWidget(const MaterialApp(home: FundingWriteScreen()));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const ValueKey('fw-title')), 'مساعدة في علاج');
      await t.enterText(find.byKey(const ValueKey('fw-amount')), '500');
      await t.enterText(find.byKey(const ValueKey('fw-desc')),
          'محتاج مساعدة في مصاريف العلاج، وأي مبلغ بيفرق معايا جدًا في الفترة دي.');
      /* the cover is a picture he uploads; the fixture build hands one in */
      await t.tap(find.byKey(const ValueKey('fw-cover')));
      await t.pumpAndSettle();
      await t.ensureVisible(find.byKey(const ValueKey('fw-submit')));
      await t.tap(find.byKey(const ValueKey('fw-submit')));
      await t.pumpAndSettle(const Duration(milliseconds: 100), EnginePhase.sendSemanticsUpdate, const Duration(seconds: 5));
    }, () => client);

    expect(paths.last, endsWith('feed/funding/publish'));
    final body = jsonDecode(bodies.last) as Map;
    expect(body['title'], 'مساعدة في علاج');
    expect(body['amount'], '500');
    expect(body['description'], contains('مصاريف العلاج'));
    expect(body['cover_image'], isNotEmpty);
    expect(body.containsKey('photos'), isFalse);
  });

  testWidgets('a short description is stopped before anything is sent', (t) async {
    await t.binding.setSurfaceSize(const Size(420, 1800));
    var calls = 0;
    final client = MockClient((r) async {
      calls++;
      return http.Response('{}', 200);
    });
    await http.runWithClient(() async {
      await t.pumpWidget(const MaterialApp(home: FundingWriteScreen()));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const ValueKey('fw-title')), 'حملة');
      await t.enterText(find.byKey(const ValueKey('fw-amount')), '500');
      await t.enterText(find.byKey(const ValueKey('fw-desc')), 'قصير');
      await t.ensureVisible(find.byKey(const ValueKey('fw-submit')));
      await t.tap(find.byKey(const ValueKey('fw-submit')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('fw-error')), findsOneWidget);
    }, () => client);
    expect(calls, 0);
  });

  testWidgets('a funding refusal comes back in the site\'s own words', (t) async {
    await t.binding.setSurfaceSize(const Size(420, 1800));
    final client = MockClient((r) async => http.Response(
        jsonEncode({'status': 'error', 'message': 'x||can_raise_funding'}), 403));
    await http.runWithClient(() async {
      await t.pumpWidget(const MaterialApp(home: FundingWriteScreen()));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const ValueKey('fw-title')), 'مساعدة في علاج');
      await t.enterText(find.byKey(const ValueKey('fw-amount')), '500');
      await t.enterText(find.byKey(const ValueKey('fw-desc')),
          'محتاج مساعدة في مصاريف العلاج، وأي مبلغ بيفرق معايا جدًا في الفترة دي.');
      await t.tap(find.byKey(const ValueKey('fw-cover')));
      await t.pumpAndSettle();
      await t.ensureVisible(find.byKey(const ValueKey('fw-submit')));
      await t.tap(find.byKey(const ValueKey('fw-submit')));
      await t.pumpAndSettle(const Duration(milliseconds: 100), EnginePhase.sendSemanticsUpdate, const Duration(seconds: 5));
      expect(find.byKey(const ValueKey('fw-error')), findsOneWidget);
      expect(find.byKey(const ValueKey('fw-submit')), findsOneWidget);
    }, () => client);
  });

  testWidgets('an offer is published with its pictures and only its own discount fields', (t) async {
    await t.binding.setSurfaceSize(const Size(420, 2200));
    final bodies = <String>[];
    final paths = <String>[];
    final client = MockClient((r) async {
      paths.add(r.url.path);
      bodies.add(r.body);
      return http.Response(jsonEncode({'status': 'success', 'data': {'post_id': 9002}}), 200);
    });

    await http.runWithClient(() async {
      await t.pumpWidget(const MaterialApp(home: OfferWriteScreen()));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('ow-category')));
      await t.pumpAndSettle();
      await t.tap(find.text('الإلكترونيات').last);
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const ValueKey('ow-title')), 'خصم على اللابتوبات');
      await t.enterText(find.byKey(const ValueKey('ow-percent')), '25');
      await t.enterText(find.byKey(const ValueKey('ow-desc')),
          'خصم 25% على كل اللابتوبات في الفرع، والعرض ساري لحد آخر الشهر على كل الموديلات.');
      await t.ensureVisible(find.byKey(const ValueKey('ow-photo')));
      await t.tap(find.byKey(const ValueKey('ow-photo')));
      await t.pumpAndSettle();
      await t.ensureVisible(find.byKey(const ValueKey('ow-submit')));
      await t.tap(find.byKey(const ValueKey('ow-submit')));
      await t.pumpAndSettle(const Duration(milliseconds: 100), EnginePhase.sendSemanticsUpdate, const Duration(seconds: 5));
    }, () => client);

    expect(paths.last, endsWith('feed/offer/publish'));
    final body = jsonDecode(bodies.last) as Map;
    expect(body['category'], '6');
    expect(body['discount_type'], 'discount_percent');
    expect(body['discount_percent'], '25');
    expect(body['discount_amount'], '');
    expect(body['buy_x'], '');
    expect(body['photos'], isA<List>());
    expect((body['photos'] as List), isNotEmpty);
    expect((body['photos'] as List).first, isA<Map>());
    expect(((body['photos'] as List).first as Map)['source'], isNotEmpty);
  });

  testWidgets('an offer with no picture is stopped before anything is sent', (t) async {
    await t.binding.setSurfaceSize(const Size(420, 2200));
    var calls = 0;
    final client = MockClient((r) async {
      calls++;
      return http.Response('{}', 200);
    });
    await http.runWithClient(() async {
      await t.pumpWidget(const MaterialApp(home: OfferWriteScreen()));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('ow-category')));
      await t.pumpAndSettle();
      await t.tap(find.text('الإلكترونيات').last);
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const ValueKey('ow-title')), 'خصم على اللابتوبات');
      await t.enterText(find.byKey(const ValueKey('ow-percent')), '25');
      await t.enterText(find.byKey(const ValueKey('ow-desc')),
          'خصم 25% على كل اللابتوبات في الفرع، والعرض ساري لحد آخر الشهر على كل الموديلات.');
      await t.ensureVisible(find.byKey(const ValueKey('ow-submit')));
      await t.tap(find.byKey(const ValueKey('ow-submit')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('ow-error')), findsOneWidget);
    }, () => client);
    expect(calls, 0);
  });
}
