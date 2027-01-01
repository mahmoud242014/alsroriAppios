import 'dart:ui' as ui;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/common/themes.dart';
import 'package:alsrori_app/providers/system_provider.dart';
import 'package:alsrori_app/providers/user_provider.dart';
import 'package:alsrori_app/screens/chats/chats_screen.dart';

import 'support/app_fonts.dart';

/// A member who is not speaking as a page opens Chats: the screen must show their own
/// conversations. It used to open on the page tab, which cannot exist without a page, and said
/// "No conversations found" to someone who has conversations.
class _SeedUser extends UserNotifier {
  @override
  Map<String, dynamic> build() => {'user_id': '227', 'user_fullname': 'Call Test'};
}

final _rows = <Map<String, dynamic>>[
  {
    'conversation_id': '71',
    'name': 'عمر خالد',
    'picture': '',
    'unread_messages': 2,
    'time': '2026-12-31 10:00:00',
    'last_message': {'message_orginal_decoded': 'ممكن أعرف سعر الباقة؟', 'time': '2026-12-31 10:00:00'},
  },
];

Future<void> _pump(WidgetTester t, List<Map<String, dynamic>> rows, {String key = 'list'}) async {
  t.view.physicalSize = const Size(390, 844);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  /* a fresh tree per case: pumping the same screen type over the previous one reuses its State,
     and the second case then measures the first case's rows */
  await t.pumpWidget(const SizedBox.shrink());
  await t.pumpWidget(ProviderScope(
    overrides: [
      systemProvider.overrideWithValue(const <String, dynamic>{
        'system_uploads': 'https://example.invalid/uploads',
        'reactions_enabled': <String, dynamic>{},
        'chat_seen_enabled': '0',
      }),
      userProvider.overrideWith(_SeedUser.new),
    ],
    child: EasyLocalization(
      supportedLocales: const [Locale('ar', 'SA')],
      path: 'assets/translations',
      fallbackLocale: const Locale('ar', 'SA'),
      startLocale: const Locale('ar', 'SA'),
      child: Builder(
        builder: (context) => MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: appTheme(context: context, isDark: false),
          locale: context.locale,
          localizationsDelegates: context.localizationDelegates,
          supportedLocales: context.supportedLocales,
          home: Directionality(
            textDirection: ui.TextDirection.rtl,
            child: ChatsScreen(key: ValueKey(key), initialConversations: rows),
          ),
        ),
      ),
    ),
  ));
  for (var i = 0; i < 10; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await t.pump(const Duration(milliseconds: 40));
  }
}

void main() {
  setUpAll(() async {
    await loadAppFonts();
    await loadIconFont();
  });

  /* one case, two pumps: this harness keeps a singleton between tests, so the empty screen is
     rendered in the same test as the filled one */
  testWidgets('no page speaking: the member sees their own list, and one empty state when it is empty',
      (t) async {
    await _pump(t, _rows);
    expect(find.text('عمر خالد'), findsOneWidget,
        reason: 'a member with conversations must see them without switching a tab');
    expect(find.byKey(const Key('chats_page_tabs')), findsNothing,
        reason: 'there is no page inbox to switch to when no page speaks');
    expect(find.text('لا يوجد دردشات'), findsNothing);

    await _pump(t, const <Map<String, dynamic>>[], key: 'empty');
    expect(find.byKey(const Key('chats_empty')), findsOneWidget);
    expect(find.byKey(const Key('chats_page_tabs')), findsNothing);
  });
}
