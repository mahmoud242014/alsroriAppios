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

/// A send empties the box and draws the message at once, then reconciles with
/// the server: the server's message replaces the row on success, and a failure
/// takes the row back and returns the text.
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

  testWidgets('the box empties at once and the row reconciles with the server',
      (t) async {
    final pending = <Map<String, dynamic>>[];
    final resolved = <String>[];

    final slow = Completer<Map<String, dynamic>>();
    chatSendRequest = (body) => slow.future;

    t.view.physicalSize = const Size(640, 1600);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);

    Future<void> pumpComposer() async {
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
                    onPendingMessage: pending.add,
                    onPendingResolved: (id, real) => resolved.add(id),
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
    }

    await pumpComposer();
    await t.enterText(find.byType(TextField), 'السلام عليكم');
    await t.pump();
    await t.testTextInput.receiveAction(TextInputAction.send);
    await t.pump();
    await t.pump(const Duration(milliseconds: 50));

    /* before the server has said anything */
    expect(pending.length, 1, reason: 'the row is drawn at once');
    expect(pending.single['message_decoded'], 'السلام عليكم');
    expect(pending.single['pending'], true);
    expect(find.text('السلام عليكم'), findsNothing,
        reason: 'the box is already empty while the send is in flight');

    /* the server answers */
    slow.complete({
      'statusCode': 200,
      'body': {
        'data': {
          'last_message': {'message_id': '77', 'message_decoded': 'السلام عليكم'}
        }
      }
    });
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    expect(resolved, [pending.single['message_id']]);

    /* a rejected send takes the row back and returns the text */
    chatSendRequest = (body) async => {'statusCode': 400, 'body': {'message': 'no'}};
    await t.enterText(find.byType(TextField), 'رسالة هتفشل');
    await t.pump();
    await t.testTextInput.receiveAction(TextInputAction.send);
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));

    expect(resolved.length, 2, reason: 'the pending row is withdrawn');
    expect(find.text('رسالة هتفشل'), findsOneWidget,
        reason: 'the text comes back so he does not lose it');
  });
}
