import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:alsrori_app/screens/feed/videos_screen.dart';
import 'package:alsrori_app/widgets/post_engagement.dart';

class _Disk extends AssetLoader {
  const _Disk();
  @override
  Future<Map<String, dynamic>?> load(String path, Locale locale) async => Map<String, dynamic>.from(
      jsonDecode(await File('$path/${locale.languageCode}-${locale.countryCode}.json').readAsString()) as Map);
}

Map<String, dynamic> _ok = {'statusCode': 200, 'body': {'status': 'success', 'data': []}};
Map<String, dynamic> _api(int c) => {'statusCode': c, 'body': {'status': 'error', 'message': 'm'}};

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    TestWidgetsFlutterBinding.ensureInitialized();
    await EasyLocalization.ensureInitialized();
  });
  late List<String> sent;
  late Future<Map<String, dynamic>> Function() next;
  setUp(() {
    sent = [];
    apiReactTimeout = const Duration(seconds: 20);
    reactSender = (path, body) {
      sent.add(path);
      return next();
    };
  });

  group('apiReactOutcome classification', () {
    final cases = <String, (Future<Map<String, dynamic>> Function(), ReactOutcome)>{
      '200 success': (() async => _ok, ReactOutcome.ok),
      '200 without success': (() async => {'statusCode': 200, 'body': {}}, ReactOutcome.unknown),
      '200 non-map': (() async => {'statusCode': 200, 'body': 'x'}, ReactOutcome.unknown),
      '500 API': (() async => _api(500), ReactOutcome.unknown),
      '429 no API shape': (() async => {'statusCode': 429, 'body': 'slow'}, ReactOutcome.unknown),
      '403 API': (() async => _api(403), ReactOutcome.rejected),
      '404 API': (() async => _api(404), ReactOutcome.rejected),
      '403 malformed body': (() async => {'statusCode': 403, 'body': null}, ReactOutcome.unknown),
      'exception': (() async => throw Exception('net'), ReactOutcome.unknown),
    };
    for (final e in cases.entries) {
      test(e.key, () async {
        next = e.value.$1;
        expect(await apiReactOutcome('9', remove: false), e.value.$2);
      });
    }
    test('timeout is unknown', () async {
      apiReactTimeout = const Duration(milliseconds: 50);
      next = () => Completer<Map<String, dynamic>>().future;
      expect(await apiReactOutcome('9', remove: false), ReactOutcome.unknown);
    });
    test('unreact uses the unreact path', () async {
      next = () async => _ok;
      await apiReactOutcome('9', remove: true);
      expect(sent, ['feed/post/unreact']);
    });
  });

  Future<void> open(WidgetTester t) async {
    t.view.physicalSize = const Size(900, 1800);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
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
          home: WatchScreen(post: {'post_id': '9', 'post_author_name': 'Bob', 'reactions_total_count': 0, 'comments': '0', 'i_react': false}),
        ),
      ),
    ));
    for (var i = 0; i < 40 && find.byKey(const ValueKey('watch-like')).evaluate().isEmpty; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
      await t.pump();
    }
  }

  Future<void> like(WidgetTester t) async {
    await t.tap(find.byKey(const ValueKey('watch-like')));
    await t.pump();
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
  }

  testWidgets('unknown, stored: count kept, read back, "Reaction saved", never resent', (t) async {
    next = () async => _api(500);
    postStateReader = (id) async => {'post_id': id, 'i_react': true, 'i_reaction': 'like', 'reactions_total_count': 1};
    await open(t);
    await like(t);
    expect(find.text('Reaction saved'), findsOneWidget);
    expect(find.descendant(of: find.byKey(const ValueKey('watch-like')), matching: find.text('1')), findsOneWidget);
    await t.pump(const Duration(seconds: 6));
    expect(sent, ['feed/post/react']);
  });

  testWidgets('unknown, not stored: back to the real state and told', (t) async {
    next = () async => _api(500);
    postStateReader = (id) async => {'post_id': id, 'i_react': false, 'reactions_total_count': 0};
    await open(t);
    await like(t);
    expect(find.text('Your reaction is not currently shown on the post. It may still be saved.'), findsOneWidget);
    expect(find.byType(SnackBarAction), findsNothing, reason: 'after unknown plus mismatch there is no action that resends the uncertain write');
    expect(find.descendant(of: find.byKey(const ValueKey('watch-like')), matching: find.text('0')), findsOneWidget);
    expect(sent.length, 1);
  });

  testWidgets('unknown and the re-read fails: unconfirmed, never shown as saved, not resent', (t) async {
    next = () async => throw Exception('net');
    postStateReader = (id) async => null;
    await open(t);
    await like(t);
    expect(find.text('Reaction not confirmed. Could not check the post.'), findsOneWidget);
    expect(find.text('Reaction saved'), findsNothing);
    expect(find.descendant(of: find.byKey(const ValueKey('watch-like')), matching: find.text('1')), findsOneWidget);
    expect(sent.length, 1);
  });

  testWidgets('known rejection reverts with Retry and does not re-read', (t) async {
    next = () async => _api(403);
    var reads = 0;
    postStateReader = (id) async {
      reads++;
      return null;
    };
    await open(t);
    await like(t);
    expect(find.text('Could not save your reaction'), findsOneWidget);
    expect(find.byType(SnackBarAction), findsOneWidget);
    expect(find.descendant(of: find.byKey(const ValueKey('watch-like')), matching: find.text('0')), findsOneWidget);
    expect(reads, 0);
  });
}
