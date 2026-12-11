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

  Future<void> pump(WidgetTester t, Map<String, dynamic> system) async {
    t.view.physicalSize = const Size(640, 1600);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(ProviderScope(
      overrides: [systemProvider.overrideWithValue(system)],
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

  testWidgets('one record control when the box is empty, and it is the only one', (t) async {
    await pump(t, {'voice_notes_chat_enabled': '1'});
    expect(find.byKey(const Key('chat_record')), findsOneWidget);
    expect(find.byKey(const Key('chat_record_cancel')), findsNothing);
    expect(find.byKey(const Key('chat_record_send')), findsNothing);
  });

  testWidgets('typing replaces the mic with send: still one control, never two', (t) async {
    await pump(t, {'voice_notes_chat_enabled': '1'});
    await t.enterText(find.byType(TextField), 'hello');
    await t.pump();
    expect(find.byKey(const Key('chat_record')), findsNothing);
    expect(find.byKey(const Key('chat_record_cancel')), findsNothing);
  });

  testWidgets('a site without voice notes shows no record control at all', (t) async {
    await pump(t, {});
    expect(find.byKey(const Key('chat_record')), findsNothing);
  });
}
