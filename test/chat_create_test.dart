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

  late List<Map<String, dynamic>> created;
  late List<Map<String, dynamic>> messaged;
  late Future<Map<String, dynamic>> Function(Map<String, dynamic>) next;

  setUp(() {
    created = [];
    messaged = [];
    chatConversationCreate = (body) {
      created.add(Map<String, dynamic>.from(body));
      return next(body);
    };
    chatSendRequest = (body) {
      messaged.add(Map<String, dynamic>.from(body));
      return next(body);
    };
    next = (b) async => {'statusCode': 200, 'body': {'status': 'success', 'data': {'conversation_id': 44, 'is_group': true}}};
  });

  Future<void> pumpNew(WidgetTester t, {void Function(Map<String, dynamic>)? onSend}) async {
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
                  selectedContacts: const [
                    {'user_id': 7, 'user_fullname': 'A', 'user_picture': ''},
                    {'user_id': 9, 'user_fullname': 'B', 'user_picture': ''},
                  ],
                  onSendMessage: onSend,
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

  testWidgets('a new multi-recipient send goes to chat/conversation with a recipients array', (t) async {
    Map<String, dynamic>? sent;
    await pumpNew(t, onSend: (d) => sent = d);
    await t.enterText(find.byType(TextField), 'hello group');
    await t.pump();
    await t.tap(find.byType(IconButton));
    await t.pump();
    await t.pump(const Duration(milliseconds: 600));
    expect(created.length, 1);
    expect(messaged, isEmpty, reason: 'a new conversation no longer goes through chat/message');
    expect(created[0]['recipients'], [7, 9], reason: 'the site wants an array of user ids');
    expect(created[0]['message'], 'hello group');
    expect(created[0].containsKey('conversation_id'), isFalse);
    expect(sent?['conversation_id'], 44, reason: 'the modal navigates by the returned conversation id');
  });

  testWidgets('the paid-conversation 403 shows the site message and keeps the text', (t) async {
    await pumpNew(t);
    next = (b) async => {'statusCode': 403, 'body': {'status': 'error', 'message': 'Paid conversations are not supported in the app'}};
    await t.enterText(find.byType(TextField), 'still here');
    await t.pump();
    await t.tap(find.byType(IconButton));
    await t.pump();
    await t.pump(const Duration(seconds: 4));
    expect(created.length, 1);
    expect(find.text('Paid conversations are not supported in the app'), findsOneWidget);
    expect(find.text('still here'), findsOneWidget, reason: 'text kept after a refusal');
    await t.pump(const Duration(seconds: 5));
    expect(created.length, 1, reason: 'never resent by itself');
  });

  testWidgets('a new conversation with empty text and no media sends nothing', (t) async {
    await pumpNew(t);
    expect(find.byType(IconButton), findsNothing, reason: 'no text and no media: no send button, matching the site (an empty conversation cannot be created)');
    expect(created, isEmpty);
    expect(messaged, isEmpty);
  });

  testWidgets('an unknown create outcome keeps the text and never resends by itself', (t) async {
    await pumpNew(t);
    next = (b) async => {'statusCode': 500, 'body': '<html>'};
    await t.enterText(find.byType(TextField), 'maybe sent');
    await t.pump();
    await t.tap(find.byType(IconButton));
    await t.pump();
    await t.pump(const Duration(milliseconds: 600));
    expect(created.length, 1);
    expect(find.text('maybe sent'), findsOneWidget, reason: 'text kept');
    await t.pump(const Duration(seconds: 5));
    expect(created.length, 1, reason: 'never resent by itself');
  });
}
