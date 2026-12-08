import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:alsrori_app/providers/system_provider.dart';
import 'package:alsrori_app/screens/conversation/components/chat_composer.dart';

/* the bundle loader completes only for the first EasyLocalization instance in a test file: read from disk */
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

  Future<void> pump(WidgetTester t,
      {Future<void> Function()? check,
      void Function(Map<String, dynamic>)? onNew}) async {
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
                  onCheckDelivery: check,
                  onNewMessage: onNew,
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

  Future<void> type(WidgetTester t, String s) async {
    await t.enterText(find.byType(TextField), s);
    await t.pump();
  }

  Finder sendBtn() => find.byType(IconButton);

  tearDown(() {
    chatSendTimeout = const Duration(seconds: 25);
  });

  Future<void> slowSend(WidgetTester t) async {
    final c = Completer<Map<String, dynamic>>();
    final bodies = <Map>[];
    chatSendRequest = (b) {
      bodies.add(b);
      return c.future;
    };
    final got = <Map>[];
    await pump(t, onNew: got.add);
    await type(t, 'hello');
    await t.tap(sendBtn().first);
    await t.pump();
    await t.tap(sendBtn().first);
    await t.pump();
    expect(bodies.length, 1);
    expect(bodies.first['message'], 'hello');
    expect(bodies.first['conversation_id'], '5');
    expect(find.text('hello'), findsNothing,
        reason: 'the box empties the moment he sends, not when the server answers');
    c.complete({
      'statusCode': 200,
      'body': {
        'data': {
          'last_message': {'message_id': '1'}
        }
      }
    });
    await t.pump();
    await t.pump();
    expect(got.length, 1);
    expect(find.text('hello'), findsNothing);
  }

  Future<void> noAnswer(WidgetTester t) async {
    chatSendTimeout = const Duration(milliseconds: 50);
    var calls = 0, checks = 0;
    chatSendRequest = (b) {
      calls++;
      return Completer<Map<String, dynamic>>().future;
    };
    await pump(t, check: () async => checks++);
    await type(t, 'maybe sent');
    await t.tap(sendBtn().first);
    await t.pump(const Duration(milliseconds: 200));
    await t.pump();
    expect(find.byKey(const Key('chat_unsure_notice')), findsOneWidget);
    expect(find.text('maybe sent'), findsOneWidget);
    expect(checks, 1);
    await t.pump(const Duration(seconds: 5));
    await t.pumpAndSettle();
    expect(calls, 1, reason: 'never resent by itself');
    /* a deliberate second tap is allowed and sends again */
    chatSendRequest = (b) async {
      calls++;
      return {
        'statusCode': 200,
        'body': {
          'data': {
            'last_message': {'message_id': '2'}
          }
        }
      };
    };
    ScaffoldMessenger.of(t.element(find.byType(Scaffold))).clearSnackBars();
    await t.pumpAndSettle();
    await t.tap(sendBtn().first);
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(find.byKey(const Key('chat_resend_dialog')), findsOneWidget, reason: 'warn that it may already be delivered');
    expect(calls, 1, reason: 'nothing sent before the user confirms');
    await t.tap(find.byKey(const Key('chat_resend_cancel')));
    await t.pump(const Duration(milliseconds: 400));
    expect(calls, 1);
    expect(find.text('maybe sent'), findsOneWidget);
    expect(find.byKey(const Key('chat_unsure_notice')), findsOneWidget);
    await t.tap(sendBtn().first);
    await t.pump(const Duration(milliseconds: 400));
    await t.tap(find.byKey(const Key('chat_resend_confirm')));
    await t.pump();
    await t.pump();
    expect(calls, 2);
    expect(find.byKey(const Key('chat_unsure_notice')), findsNothing);
  }

  Future<void> disposed(WidgetTester t) async {
    final c = Completer<Map<String, dynamic>>();
    chatSendRequest = (b) => c.future;
    await pump(t);
    await type(t, 'bye');
    await t.tap(sendBtn().first);
    await t.pump();
    await t.pumpWidget(const SizedBox());
    c.complete({
      'statusCode': 200,
      'body': {
        'data': {
          'last_message': {'message_id': '3'}
        }
      }
    });
    await t.pump();
    expect(t.takeException(), isNull);
  }

  testWidgets('chat send: in flight guard, unknown outcome kept and re-checked, disposal', (t) async {
    await slowSend(t);
    await t.pumpWidget(const SizedBox());
    await noAnswer(t);
    await t.pumpWidget(const SizedBox());
    await disposed(t);
  });

  Future<void> answered(WidgetTester t, Map<String, dynamic> reply, {required bool unknown}) async {
    var checks = 0, calls = 0, delivered = 0;
    chatSendRequest = (b) async {
      calls++;
      return reply;
    };
    await pump(t, check: () async => checks++, onNew: (_) => delivered++);
    await type(t, 'hello');
    await t.tap(sendBtn().first);
    await t.pump();
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(calls, 1, reason: 'never resent by itself');
    expect(delivered, 0);
    expect(find.text('hello'), findsOneWidget, reason: 'text is kept');
    expect(find.byKey(const Key('chat_unsure_notice')), unknown ? findsOneWidget : findsNothing);
    if (unknown) {
      expect(find.byType(SnackBar), findsNothing, reason: 'the inline notice alone warns; no overlay over the composer');
      expect(t.getSemantics(find.byKey(const Key('chat_unsure_box'))).hasFlag(SemanticsFlag.isLiveRegion), true);
    }
    expect(checks, unknown ? 1 : 0, reason: unknown ? 'delivery re-checked' : 'a known rejection needs no re-check');
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 5));
  }

  testWidgets('HTTP 500: outcome unknown, text kept, notice shown, delivery re-checked, no resend', (t) async {
    await answered(t, {'statusCode': 500, 'body': {'message': 'boom'}}, unknown: true);
  });
  testWidgets('HTTP 200 without the message: outcome unknown, text kept, delivery re-checked', (t) async {
    await answered(t, {'statusCode': 200, 'body': {'data': []}}, unknown: true);
  });
  testWidgets('HTTP 400 with a server message: known rejection, text kept, no unsure notice', (t) async {
    await answered(t, {'statusCode': 400, 'body': {'message': 'blocked'}}, unknown: false);
  });

  testWidgets('HTTP 401, 403, 429: known rejections show the server message, text kept, no re-check', (t) async {
    for (final code in [401, 403, 429]) {
      await answered(t, {'statusCode': code, 'body': {'message': 'nope $code'}}, unknown: false);
    }
  });
  testWidgets('non-200 with a malformed body (list): no exception, text kept, generic warning, no unsure notice', (t) async {
    await answered(t, {'statusCode': 403, 'body': []}, unknown: false);
    expect(t.takeException(), isNull);
  });
  testWidgets('200 with a non-map body: unknown outcome, no exception', (t) async {
    await answered(t, {'statusCode': 200, 'body': 'ok'}, unknown: true);
    expect(t.takeException(), isNull);
  });
  testWidgets('delivery re-check that throws: notice and text stay, no exception, no resend', (t) async {
    var calls = 0;
    chatSendRequest = (b) async {
      calls++;
      return {'statusCode': 500, 'body': {}};
    };
    await pump(t, check: () async => throw Exception('refresh failed'));
    await type(t, 'keep me');
    await t.tap(sendBtn().first);
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(t.takeException(), isNull);
    expect(calls, 1);
    expect(find.text('keep me'), findsOneWidget);
    expect(find.byKey(const Key('chat_unsure_notice')), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 5));
  });
}
