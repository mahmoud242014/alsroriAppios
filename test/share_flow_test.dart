import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:alsrori_app/widgets/post_engagement.dart';

class _Disk extends AssetLoader {
  const _Disk();
  @override
  Future<Map<String, dynamic>?> load(String path, Locale locale) async => Map<String, dynamic>.from(
      jsonDecode(await File('$path/${locale.languageCode}-${locale.countryCode}.json').readAsString()) as Map);
}

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    TestWidgetsFlutterBinding.ensureInitialized();
    await EasyLocalization.ensureInitialized();
  });
  late int calls;
  late Future<Map<String, dynamic>> Function(String) next;
  setUp(() {
    calls = 0;
    shareUnsurePosts.clear();
    shareTimeout = const Duration(seconds: 20);
    shareSender = (id, {message = '', target = 'timeline', targetId = ''}) {
      calls++;
      return next(id);
    };
    shareTargetsReader = () async => {'statusCode': 404, 'body': {}};
  });
  const plainQ = 'Share this post to your timeline?';
  const warnQ = 'This post may already have been shared. Sharing it again could show it twice. Share it again?';
  const unsure = 'Not confirmed as shared. Check your timeline before sharing again.';

  Future<void> open(WidgetTester t) async {
    await t.pumpWidget(EasyLocalization(
      supportedLocales: const [Locale('en', 'US')],
      path: 'assets/translations',
      assetLoader: const _Disk(),
      fallbackLocale: const Locale('en', 'US'),
      startLocale: const Locale('en', 'US'),
      child: Builder(
        builder: (context) => MaterialApp(
          locale: context.locale,
          supportedLocales: context.supportedLocales,
          localizationsDelegates: context.localizationDelegates,
          home: Builder(
              builder: (ctx) => Scaffold(
                  body: Center(child: ElevatedButton(onPressed: () => sharePostFlow(ctx, '9'), child: const Text('go'))))),
        ),
      ),
    ));
    for (var i = 0; i < 40 && find.text('go').evaluate().isEmpty; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
      await t.pump();
    }
  }

  Future<void> share(WidgetTester t) async {
    await t.tap(find.text('go'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 500));
    await t.tap(find.widgetWithText(FilledButton, 'Share'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 600));
  }

  for (final c in <String, Map<String, dynamic>>{
    '500': {'statusCode': 500, 'body': {'status': 'error', 'message': 'x'}},
    '200 without success': {'statusCode': 200, 'body': {}},
    '200 non-map': {'statusCode': 200, 'body': 'ok'},
    '429 proxy': {'statusCode': 429, 'body': 'slow'},
    '404 malformed': {'statusCode': 404, 'body': null},
  }.entries) {
    testWidgets('share ${c.key}: unknown, no retry action, next share warns first', (t) async {
      next = (id) async => c.value;
      await open(t);
      await share(t);
      expect(find.text(unsure), findsOneWidget);
      expect(find.text('Retry'), findsNothing);
      await t.pump(const Duration(seconds: 6));
      expect(calls, 1);
      await t.tap(find.text('go'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
      expect(find.text(warnQ), findsOneWidget);
      expect(find.text(plainQ), findsNothing);
    });
  }

  testWidgets('share timeout and exception are unknown', (t) async {
    shareTimeout = const Duration(milliseconds: 100);
    next = (id) => Completer<Map<String, dynamic>>().future;
    await open(t);
    await share(t);
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text(unsure), findsOneWidget);
    next = (id) async => throw Exception('net');
    await t.pump(const Duration(seconds: 6));
    await share(t);
  });

  testWidgets('share 403 is a known rejection with Retry; success clears the warning', (t) async {
    next = (id) async => {'statusCode': 403, 'body': {'status': 'error', 'message': 'm'}};
    await open(t);
    await share(t);
    expect(find.text('Could not share the post'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
    expect(find.text(unsure), findsNothing);
    shareUnsurePosts.add(shareKey('9'));
    next = (id) async => {'statusCode': 200, 'body': {'status': 'success', 'message': 'ok', 'data': []}};
    await t.pump(const Duration(seconds: 6));
    await t.tap(find.text('go'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 500));
    expect(find.text(warnQ), findsOneWidget);
    await t.tap(find.widgetWithText(FilledButton, 'Share'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 600));
    expect(find.text('Post shared to your timeline'), findsOneWidget);
    expect(shareUnsurePosts.contains(shareKey('9')), isFalse);
  });
}
