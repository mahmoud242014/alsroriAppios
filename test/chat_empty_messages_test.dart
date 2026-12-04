import 'dart:convert';
import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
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
  Map<String, dynamic> build() =>
      {'user_id': '1', 'user_fullname': 'Me', 'user_picture': 'https://example.com/a.jpg'};
}

/// A conversation with no messages is normal: a brand-new chat, or one whose messages were all
/// deleted. The screen used to read `.last` on that empty list and throw.
void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    TestWidgetsFlutterBinding.ensureInitialized();
    await EasyLocalization.ensureInitialized();
  });

  Future<void> open(WidgetTester t, {required bool seenList}) async {
    t.view.physicalSize = const Size(720, 1600);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    chatRefreshClock = () => DateTime(2026);
    addTearDown(() => chatRefreshClock = null);
    chatScreenApi = (endpoint, {queryParameters}) async {
      if (endpoint == 'chat/conversation') {
        return {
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
              'messages': <dynamic>[],
              if (seenList) 'seen_name_list': 'Friend',
            }
          }
        };
      }
      return {
        'statusCode': 200,
        'body': {
          'data': {'messages': <dynamic>[], 'typing_name_list': '', 'seen_name_list': seenList ? 'Friend' : ''}
        }
      };
    };
    await mockNetworkImagesFor(() async {
      await t.pumpWidget(ProviderScope(
        overrides: [
          userProvider.overrideWith(() => _U()),
          systemProvider.overrideWith((ref) => {
                'system_uploads': 'u',
                'chat_heartbeat': '10',
                'reactions_enabled': <String, dynamic>{},
              })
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
      for (var i = 0; i < 8 && find.byType(ChatComposer).evaluate().isEmpty; i++) {
        await t.runAsync(() => Future.delayed(const Duration(milliseconds: 100)));
        await t.pump(const Duration(milliseconds: 100));
      }
    });
  }

  testWidgets('a conversation with no messages still opens and shows the composer', (t) async {
    await open(t, seenList: false);
    expect(t.takeException(), isNull);
    expect(find.byType(ChatComposer), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 30));
  });

  testWidgets('a seen list on an empty conversation does not crash the load', (t) async {
    await open(t, seenList: true);
    expect(t.takeException(), isNull);
    expect(find.byType(ChatComposer), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 30));
  });
}
