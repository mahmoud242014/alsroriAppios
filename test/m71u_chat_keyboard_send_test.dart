import 'dart:convert';
import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/providers/system_provider.dart';
import 'package:alsrori_app/screens/conversation/components/chat_composer.dart';

/// The keyboard's own send key sends the message, like the arrow does. One
/// composer, one behaviour, whichever way he sends it.
class _DiskAssetLoader extends AssetLoader {
  const _DiskAssetLoader();

  @override
  Future<Map<String, dynamic>?> load(String path, Locale locale) async {
    final code = (locale.countryCode == null || locale.countryCode!.isEmpty)
        ? locale.languageCode
        : '${locale.languageCode}-${locale.countryCode}';
    return Map<String, dynamic>.from(
        jsonDecode(await File('$path/$code.json').readAsString()) as Map);
  }
}

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    TestWidgetsFlutterBinding.ensureInitialized();
    await EasyLocalization.ensureInitialized();
  });

  testWidgets('the keyboard send action sends once and clears the box',
      (t) async {
    final sent = <Map<String, dynamic>>[];
    chatSendRequest = (body) async {
      sent.add(body);
      return {
        'statusCode': 200,
        'body': {
          'data': {'message_id': '1', 'text': body['message']}
        }
      };
    };
    addTearDown(() => chatSendRequest = (body) => Future.error('unset'));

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
    for (var i = 0;
        i < 30 && find.byType(TextField).evaluate().isEmpty;
        i++) {
      await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)));
      await t.pump();
    }

    await t.enterText(find.byType(TextField), 'السلام عليكم');
    await t.pump();
    await t.testTextInput.receiveAction(TextInputAction.send);
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));

    expect(sent.length, 1, reason: 'one message, sent once');
    expect(sent.single['message'], 'السلام عليكم');
    expect(find.text('السلام عليكم'), findsNothing,
        reason: 'the box is empty once the send lands');
  });
}
