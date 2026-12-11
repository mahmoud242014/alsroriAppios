import 'dart:convert';
import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:alsrori_app/providers/system_provider.dart';
import 'package:alsrori_app/screens/conversation/components/chat_composer.dart';

class _DiskAssetLoader extends AssetLoader {
  const _DiskAssetLoader();
  @override
  Future<Map<String, dynamic>?> load(String path, Locale locale) async {
    final code = (locale.countryCode == null || locale.countryCode!.isEmpty)
        ? locale.languageCode
        : '${locale.languageCode}-${locale.countryCode}';
    return Map<String, dynamic>.from(jsonDecode(await File('$path/$code.json').readAsString()) as Map);
  }
}

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    TestWidgetsFlutterBinding.ensureInitialized();
    await EasyLocalization.ensureInitialized();
  });

  tearDown(() {
    chatSendDebugLog = false;
    chatSendDebugSink = (line) => debugPrint(line);
    chatSendRequest = (body) => Future.value({'statusCode': 200, 'body': {'data': {}}});
  });

  testWidgets('with the flag on, the send leaves a line with the URL, the text length and the body bytes',
      (t) async {
    const text = 'السلام عليكم ورحمة الله';
    final lines = <String>[];
    chatSendDebugLog = true;
    chatSendDebugSink = lines.add;
    chatSendRequest = (body) async => {
          'statusCode': 200,
          'body': {
            'data': {'message_id': '9'}
          }
        };

    t.view.physicalSize = const Size(640, 1600);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(ProviderScope(
      overrides: [systemProvider.overrideWithValue(<String, dynamic>{})],
      child: EasyLocalization(
        supportedLocales: const [Locale('en', 'US')],
        path: 'assets/translations',
        assetLoader: const _DiskAssetLoader(),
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
                ),
              ),
            ),
          ),
        ),
      ),
    ));
    for (var i = 0; i < 30 && find.byType(TextField).evaluate().isEmpty; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
      await t.pump();
    }
    await t.enterText(find.byType(TextField), text);
    await t.pump();
    await t.tap(find.byWidgetPredicate((w) => w is IconButton).first);
    await t.pump();
    await t.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
    await t.pump();

    final sent = lines.firstWhere((l) => l.contains('chat send ➜'), orElse: () => '');
    expect(sent, isNotEmpty, reason: 'the send must leave a debug line');
    expect(sent, contains('/apis/php/chat/message'));
    expect(sent, contains('${text.runes.length} runes'));
    // the byte count is the real wire size of the JSON body, not the character count
    final body = jsonEncode({'message': text, 'conversation_id': '5'});
    expect(sent, contains('${utf8.encode(body).length} bytes'));
    expect(lines.any((l) => l.contains('chat send answer ➜ 200')), isTrue,
        reason: 'the answer sits next to the request line');
  });

  testWidgets('with the flag off, nothing is logged', (t) async {
    final lines = <String>[];
    chatSendDebugLog = false;
    chatSendDebugSink = lines.add;
    chatSendRequest = (body) async => {
          'statusCode': 200,
          'body': {
            'data': {'message_id': '9'}
          }
        };
    t.view.physicalSize = const Size(640, 1600);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(ProviderScope(
      overrides: [systemProvider.overrideWithValue(<String, dynamic>{})],
      child: EasyLocalization(
        supportedLocales: const [Locale('en', 'US')],
        path: 'assets/translations',
        assetLoader: const _DiskAssetLoader(),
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
                ),
              ),
            ),
          ),
        ),
      ),
    ));
    for (var i = 0; i < 30 && find.byType(TextField).evaluate().isEmpty; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
      await t.pump();
    }
    await t.enterText(find.byType(TextField), 'hello');
    await t.pump();
    await t.tap(find.byWidgetPredicate((w) => w is IconButton).first);
    await t.pump();
    await t.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
    await t.pump();
    expect(lines.where((l) => l.contains('chat send ➜')), isEmpty);
  });
}
