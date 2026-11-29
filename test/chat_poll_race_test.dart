import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:network_image_mock/network_image_mock.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:alsrori_app/providers/system_provider.dart';
import 'package:alsrori_app/providers/user_provider.dart';
import 'package:alsrori_app/screens/conversation/components/chat_composer.dart';
import 'package:alsrori_app/screens/conversation/conversation_screen.dart';

class _Disk extends AssetLoader {
  const _Disk();
  @override
  Future<Map<String, dynamic>?> load(String path, Locale locale) async => Map<String, dynamic>.from(
      jsonDecode(await File('$path/${locale.languageCode}-${locale.countryCode}.json').readAsString()) as Map);
}

class _U extends UserNotifier {
  @override
  Map<String, dynamic> build() => {
        'user_id': '1',
        'user_fullname': 'Me',
        'user_picture': 'https://example.com/a.jpg'
      };
}

Map<String, dynamic> _msg(String id, String uid, {String? text, bool noId = false}) => {
      'message_id': noId ? null : id,
      'user_id': uid,
      'user_fullname': 'N',
      'user_picture': 'https://example.com/a.jpg',
      'message_decoded': text ?? 'hello $id',
      'image': '',
      'video': '',
      'voice_note': '',
      'time': '2026-11-29 10:00:00',
      'reactions': <String, dynamic>{},
      'reactions_total_count': 0,
      'post': null,
    };

/// Duplicate guards for the two places that append to the open conversation (poll answer, send
/// success). Dedupe is by a valid message id only; missing ids and same text with other ids stay.
void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    TestWidgetsFlutterBinding.ensureInitialized();
    await EasyLocalization.ensureInitialized();
  });
  tearDown(() {
    chatSendRequest = (body) async => {'statusCode': 500, 'body': {}};
  });

  Map<String, dynamic> pollAns(List msgs) =>
      {'statusCode': 200, 'body': {'data': {'messages': msgs, 'typing_name_list': '', 'seen_name_list': ''}}};

  Future<void> run(WidgetTester t, Future<void> Function(List asked, void Function(Future<Map<String, dynamic>> Function()? h) setPoll, DateTime Function() clock, void Function(Duration d) adv) body) async {
    t.view.physicalSize = const Size(720, 1600);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    var fake = DateTime(2026);
    chatRefreshClock = () => fake;
    addTearDown(() => chatRefreshClock = null);
    Future<Map<String, dynamic>> Function()? poll;
    final asked = [];
    chatScreenApi = (endpoint, {queryParameters}) {
      if (endpoint == 'chat/conversation') {
        return Future.value({
          'statusCode': 200,
          'body': {
            'data': {
              'conversation_id': '5', 'multiple_recipients': false, 'user_is_online': '1', 'user_last_seen': '',
              'name': 'Friend', 'picture': 'https://example.com/b.jpg', 'has_more': '0', 'user_id': '2',
              'messages': [_msg('1', '2')],
            }
          }
        });
      }
      asked.add(queryParameters?['last_message_id']);
      return poll != null ? poll!() : Future.value(pollAns([]));
    };
    await mockNetworkImagesFor(() async {
      await t.pumpWidget(ProviderScope(
        overrides: [
          userProvider.overrideWith(() => _U()),
          systemProvider.overrideWith((ref) => {'system_uploads': 'u', 'chat_heartbeat': '10', 'reactions_enabled': <String, dynamic>{}})
        ],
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
              home: const ConversationScreen(conversationId: '5', userId: '2'),
            ),
          ),
        ),
      ));
      for (var i = 0; i < 6 && find.byType(ChatComposer).evaluate().isEmpty; i++) {
        await t.runAsync(() => Future.delayed(const Duration(milliseconds: 100)));
        await t.pump(const Duration(milliseconds: 100));
      }
      expect(find.byType(ChatComposer), findsOneWidget);
      await body(asked, (h) => poll = h, () => fake, (d) => fake = fake.add(d));
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 30));
    });
  }

  Future<void> resume(WidgetTester t, void Function(Duration) adv) async {
    adv(const Duration(seconds: 10));
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pump();
    await t.pump(const Duration(milliseconds: 200));
  }

  Future<void> send(WidgetTester t, String text) async {
    await t.enterText(find.byType(TextField), text);
    await t.pump();
    await t.tap(find.byType(IconButton).first);
    await t.pump();
    await t.pump(const Duration(milliseconds: 200));
  }

  testWidgets('late poll answer carrying a message the send already appended shows it once', (t) async {
    final hold = Completer<Map<String, dynamic>>();
    chatSendRequest = (b) async => {'statusCode': 200, 'body': {'data': {'last_message': _msg('2', '1')}}};
    await run(t, (asked, setPoll, clock, adv) async {
      setPoll(() => hold.future);
      adv(const Duration(seconds: 10));
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pump();
      expect(asked, ['1']);
      await send(t, 'hi');
      expect(find.textContaining('hello 2'), findsOneWidget);
      hold.complete(pollAns([_msg('2', '1')]));
      setPoll(null);
      await t.pump(const Duration(milliseconds: 200));
      expect(find.textContaining('hello 2'), findsOneWidget, reason: 'must not be duplicated');
    });
  });

  testWidgets('reverse order: poll shows message 2 first, then the send response arrives: shown once', (t) async {
    final sendGate = Completer<Map<String, dynamic>>();
    chatSendRequest = (b) => sendGate.future;
    await run(t, (asked, setPoll, clock, adv) async {
      await t.enterText(find.byType(TextField), 'hi');
      await t.pump();
      await t.tap(find.byType(IconButton).first);
      await t.pump();
      setPoll(() => Future.value(pollAns([_msg('2', '1')])));
      await resume(t, adv);
      expect(find.textContaining('hello 2'), findsOneWidget, reason: 'poll showed it');
      sendGate.complete({'statusCode': 200, 'body': {'data': {'last_message': _msg('2', '1')}}});
      await t.pump(const Duration(milliseconds: 200));
      expect(find.textContaining('hello 2'), findsOneWidget, reason: 'send response must not repeat it');
    });
  });

  testWidgets('the same poll answer delivered twice shows each message once', (t) async {
    await run(t, (asked, setPoll, clock, adv) async {
      setPoll(() => Future.value(pollAns([_msg('3', '2')])));
      await resume(t, adv);
      await resume(t, adv);
      await resume(t, adv);
      expect(asked.length, greaterThanOrEqualTo(2), reason: 'polled more than once');
      expect(find.textContaining('hello 3'), findsOneWidget);
    });
  });

  testWidgets('different ids with the same text, and messages with an empty id, are all kept', (t) async {
    await run(t, (asked, setPoll, clock, adv) async {
      setPoll(() => Future.value(pollAns([
            _msg('4', '2', text: 'same words'),
            _msg('5', '2', text: 'same words'),
            _msg('', '2', text: 'no id one'),
            _msg('', '2', text: 'no id one'),
          ])));
      await resume(t, adv);
      expect(find.text('same words'), findsNWidgets(2));
      expect(find.text('no id one'), findsNWidgets(2));
    });
  });
}
