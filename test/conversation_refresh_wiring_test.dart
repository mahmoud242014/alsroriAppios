import 'dart:async';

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

class _U extends UserNotifier {
  @override
  Map<String, dynamic> build() => {
        'user_id': '1',
        'user_fullname': 'Me',
        'user_picture': 'https://example.com/a.jpg'
      };
}

Map<String, dynamic> _msg(String id, String uid) => {
      'message_id': id,
      'user_id': uid,
      'user_fullname': 'N',
      'user_picture': 'https://example.com/a.jpg',
      'message_decoded': 'hello $id',
      'image': '',
      'video': '',
      'voice_note': '',
      'time': '2026-11-29 10:00:00',
      'reactions': <String, dynamic>{},
      'reactions_total_count': 0,
      'post': null,
    };

/// Proves the screen itself (not just the gate) reaches the shared guarded poll on a successful
/// send and on resume, never overlaps an in-flight poll, debounces bursts, and stops after dispose.
void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    TestWidgetsFlutterBinding.ensureInitialized();
    await EasyLocalization.ensureInitialized();
  });
  tearDown(() {
    chatSendRequest = (body) async => {'statusCode': 500, 'body': {}};
  });

  testWidgets(
      'send success and resume reach the guarded poll; no overlap; dispose stops it',
      (t) async {
    t.view.physicalSize = const Size(720, 1600);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    final errors = <FlutterErrorDetails>[];
    final old = FlutterError.onError;
    FlutterError.onError = (d) {
      final m = d.exceptionAsString();
      if (m.contains('statusCode') ||
          m.contains('HttpException') ||
          m.contains('overflowed')) return;
      errors.add(d);
    };

    var fake = DateTime(2026);
    chatRefreshClock = () => fake;
    addTearDown(() => chatRefreshClock = null);
    var polls = 0;
    Completer<Map<String, dynamic>>? hold;
    chatScreenApi = (endpoint, {queryParameters}) {
      if (endpoint == 'chat/conversation') {
        return Future.value({
          'statusCode': 200,
          'body': {
            'data': {
              'conversation_id': '5',
              'multiple_recipients': false,
              'user_is_online': '1',
              'user_last_seen': '',
              'name': 'Friend',
              'picture': 'https://example.com/b.jpg',
              'has_more': '0',
              'user_id': '2',
              'messages': [_msg('1', '2')],
            }
          }
        });
      }
      polls++;
      if (hold != null) return hold!.future;
      return Future.value({
        'statusCode': 200,
        'body': {
          'data': {'messages': [], 'typing_name_list': '', 'seen_name_list': ''}
        }
      });
    };
    chatSendRequest = (b) async => {
          'statusCode': 200,
          'body': {
            'data': {'last_message': _msg('2', '1')}
          }
        };

    try {
      await mockNetworkImagesFor(() async {
        await t.pumpWidget(ProviderScope(
          overrides: [
            userProvider.overrideWith(() => _U()),
            systemProvider.overrideWith((ref) => {
                  'system_uploads': 'u',
                  'chat_heartbeat': '10',
                  'reactions_enabled': <String, dynamic>{}
                })
          ],
          child: EasyLocalization(
            supportedLocales: const [Locale('en', 'US')],
            path: 'assets/translations',
            fallbackLocale: const Locale('en', 'US'),
            startLocale: const Locale('en', 'US'),
            child: Builder(
              builder: (context) => MaterialApp(
                locale: context.locale,
                supportedLocales: context.supportedLocales,
                localizationsDelegates: context.localizationDelegates,
                home:
                    const ConversationScreen(conversationId: '5', userId: '2'),
              ),
            ),
          ),
        ));
        await t.pump();
        await t.pump(const Duration(milliseconds: 200));
        expect(find.byType(ChatComposer), findsOneWidget,
            reason: 'conversation loaded');
        expect(polls, 0, reason: 'no poll yet; steady timer is 10 s');

        /* successful send -> one refresh through the guarded poll */
        await t.enterText(find.byType(TextField), 'hi');
        await t.pump();
        await t.tap(find.byType(IconButton).first);
        await t.pump();
        await t.pump(const Duration(milliseconds: 200));
        expect(polls, 1, reason: 'send success requests a refresh');

        /* resume burst right after: debounced (3 s) */
        for (var i = 0; i < 4; i++) {
          fake = fake.add(const Duration(milliseconds: 200));
          t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
          await t.pump(const Duration(milliseconds: 200));
        }
        expect(polls, 1, reason: 'burst within 3 s adds nothing');

        /* after the gap a resume polls; while that poll is in flight another resume does not overlap */
        await t.pump(const Duration(seconds: 3));
        fake = fake.add(const Duration(seconds: 3));
        hold = Completer();
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await t.pump();
        expect(polls, 2, reason: 'resume after the gap polls');
        await t.pump(const Duration(seconds: 4));
        fake = fake.add(const Duration(seconds: 4));
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await t.pump();
        expect(polls, 2, reason: 'in-flight poll is shared, no overlap');
        hold!.complete({
          'statusCode': 200,
          'body': {
            'data': {
              'messages': [],
              'typing_name_list': '',
              'seen_name_list': ''
            }
          }
        });
        hold = null;
        await t.pump(const Duration(milliseconds: 100));

        /* dispose: unmount, then resume: nothing */
        await t.pumpWidget(const SizedBox());
        final before = polls;
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await t.pump(const Duration(seconds: 5));
        expect(polls, before, reason: 'no refresh after dispose');
        await t.pump(const Duration(seconds: 30));
      });
    } finally {
      FlutterError.onError = old;
    }
    expect(errors.map((e) => e.exceptionAsString().split('\n').first).toList(),
        isEmpty);
  });
}
