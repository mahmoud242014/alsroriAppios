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
    chatSendRequest = (body) => Future.value({'statusCode': 200, 'body': {'data': {}}});
  });

  Future<void> pump(WidgetTester t) async {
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
  }

  testWidgets('a multi-word Arabic message leaves the composer whole', (t) async {
    const text = 'السلام عليكم ورحمة الله';
    final bodies = <Map<String, dynamic>>[];
    chatSendRequest = (body) async {
      bodies.add(Map<String, dynamic>.from(body));
      return {'statusCode': 200, 'body': {'data': {'message_id': '9'}}};
    };
    await pump(t);
    await t.enterText(find.byType(TextField), text);
    await t.pump();
    // the send control is the arrow that replaces the mic once there is text
    final send = find.byWidgetPredicate((w) => w is IconButton);
    expect(send, findsWidgets);
    await t.tap(send.first);
    await t.pump();
    await t.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
    await t.pump();

    expect(bodies, isNotEmpty, reason: 'a send must reach the request');
    final sent = bodies.first['message'];
    expect(sent, text, reason: 'the whole message, character for character');
    expect(sent.length, text.length);
    expect(sent.toString().runes.length, text.runes.length,
        reason: 'no character is dropped and none is split');
  });
}
