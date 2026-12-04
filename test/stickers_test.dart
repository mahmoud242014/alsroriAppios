import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:alsrori_app/providers/system_provider.dart';
import 'package:alsrori_app/screens/conversation/components/chat_composer.dart';
import 'package:alsrori_app/widgets/stickers.dart';

class _Disk extends AssetLoader {
  const _Disk();
  @override
  Future<Map<String, dynamic>?> load(String path, Locale locale) async => Map<String, dynamic>.from(
      jsonDecode(await File('$path/${locale.languageCode}-${locale.countryCode}.json').readAsString()) as Map);
}

const st1 = Sticker(id: '1', image: 'https://alsrori.com/uploads/stickers/1.png', token: ':STK-1:', thumb: 'https://alsrori.com/uploads/stickers/1_t.png');
const st2 = Sticker(id: '2', image: 'https://alsrori.com/uploads/stickers/2.gif', token: ':STK-2:');
const list = [st1, st2];

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    TestWidgetsFlutterBinding.ensureInitialized();
    await EasyLocalization.ensureInitialized();
  });
  setUp(() => resetStickersCache());

  test('loader parses the list, caches it, and answers null on unreadable routes', () async {
    var calls = 0;
    stickersReader = () async {
      calls++;
      return {'statusCode': 200, 'body': {'status': 'success', 'data': [
        {'id': 1, 'image': 'https://alsrori.com/uploads/stickers/1.png', 'token': ':STK-1:', 'image_thumb': 'https://alsrori.com/uploads/stickers/1_t.png'},
        {'id': 2, 'image': 'https://alsrori.com/uploads/stickers/2.gif', 'token': ':STK-2:'},
        {'id': 3, 'image': '', 'token': ':STK-3:'},
      ]}};
    };
    final l = await loadStickers(fresh: true);
    expect(l, isNotNull);
    expect(l!.length, 2);
    expect(l.first.thumb, contains('1_t.png'));
    expect(l.last.thumb, '');
    await loadStickers();
    expect(calls, 1, reason: 'second read comes from the cache');
    resetStickersCache();
    stickersReader = () async => {'statusCode': 404, 'body': {}};
    expect(await loadStickers(fresh: true), isNull);
    stickersReader = () async => throw Exception('net');
    expect(await loadStickers(fresh: true), isNull);
  });

  test('split: tokens count at the start or after a space only; unknown tokens stay text', () {
    final parts = splitStickerTokens('hi :STK-1: x:STK-2: :STK-9:', list);
    expect(parts.whereType<Sticker>().single.token, ':STK-1:');
    expect(parts.whereType<String>().join('|'), contains('x:STK-2:'));
    expect(parts.whereType<String>().join('|'), contains(':STK-9:'));
    expect(hasStickerToken(':STK-2:', list), isTrue);
    expect(hasStickerToken('no stickers', list), isFalse);
  });

  testWidgets('sticker text renders an inline image and keeps the rest as text', (t) async {
    await t.pumpWidget(MaterialApp(home: Scaffold(body: stickerText('look :STK-1: nice', list))));
    expect(find.byType(Image), findsOneWidget);
    final rich = t.widget<Text>(find.byType(Text).first);
    final spans = (rich.textSpan as TextSpan).children!;
    expect(spans.whereType<TextSpan>().map((s) => s.text).join(), 'look  nice');
  });

  Future<void> pumpComposer(WidgetTester t, {Map<String, dynamic>? sent}) async {
    t.view.physicalSize = const Size(640, 1600);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(ProviderScope(
      overrides: [systemProvider.overrideWithValue(<String, dynamic>{})],
      child: EasyLocalization(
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
            home: Scaffold(
              body: Align(
                alignment: Alignment.bottomCenter,
                child: ChatComposer(
                  key: UniqueKey(),
                  conversation: const {'conversation_id': '5'},
                  onNewMessage: sent != null ? (m) => sent.addAll({'new': m}) : null,
                ),
              ),
            ),
          ),
        ),
      ),
    ));
    for (var i = 0; i < 40 && find.byType(TextField).evaluate().isEmpty; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
      await t.pump();
    }
    await t.runAsync(() => Future.delayed(const Duration(milliseconds: 100)));
    await t.pump();
  }

  testWidgets('composer hides the sticker button when the route is unreadable', (t) async {
    stickersReader = () async => {'statusCode': 404, 'body': {}};
    resetStickersCache();
    await pumpComposer(t);
    expect(find.byKey(const Key('sticker-btn')), findsNothing);
  });

  testWidgets('picker inserts the raw token; send posts it raw', (t) async {
    stickersReader = () async => {'statusCode': 200, 'body': {'status': 'success', 'data': [
      {'id': 1, 'image': 'https://alsrori.com/uploads/stickers/1.png', 'token': ':STK-1:'},
    ]}};
    resetStickersCache();
    Map<String, dynamic>? body;
    chatSendRequest = (b) async {
      body = b;
      return {'statusCode': 200, 'body': {'status': 'success', 'data': {'message_id': '77'}}};
    };
    await pumpComposer(t);
    expect(find.byKey(const Key('sticker-btn')), findsOneWidget);
    await t.tap(find.byKey(const Key('sticker-btn')));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('sticker-grid')), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('sticker-1')));
    await t.pumpAndSettle();
    final field = t.widget<TextField>(find.byType(TextField));
    expect(field.controller!.text, ':STK-1: ');
    await t.tap(find.byType(IconButton).last);
    await t.pump();
    await t.pump(const Duration(milliseconds: 600));
    expect(body, isNotNull);
    expect(body!['message'], ':STK-1: ');
    expect(body!['conversation_id'], '5');
  });
}
