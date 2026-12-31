import 'dart:io';
import 'dart:ui' as ui;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/common/themes.dart';
import 'package:alsrori_app/screens/chats/components/conversation_item.dart';
import 'package:alsrori_app/utilities/chat_identity.dart';
import 'package:alsrori_app/utilities/managed_pages.dart';

import 'support/app_fonts.dart';

/// The page's inbox, drawn from the site's real answer: the member's own name, the words without
/// markup, and a relative time instead of a raw timestamp.
void main() {
  setUpAll(() async {
    await loadAppFonts();
    await loadIconFont();
  });

  testWidgets('the page inbox row in the light', (t) async {
    t.view.physicalSize = const Size(1170, 700);
    t.view.devicePixelRatio = 3.0;
    addTearDown(t.view.reset);

    const page = ManagedPage(id: '13', name: 'Page Notify Test', picture: '');
    /* the answer the site gave for conversation 67 on 31/12, with markup in one row and an object
       last_message in the other, which is what the app has to read */
    final rows = [
      conversationRowFromPageApi({
        'conversation_id': 67,
        'user_id': 228,
        'user_fullname': 'Call Test',
        'user_name': 'calltest_b',
        'user_picture': '',
        'last_message': 'Page Notify Test: رسالة من 228 لصفحة 13',
        'last_message_time': '2026-12-31 11:29:57',
        'last_message_id': '412',
        'unread_count': 1,
      }, page),
      conversationRowFromPageApi({
        'conversation_id': 68,
        'user_id': 229,
        'user_fullname': 'Test Member Two',
        'user_name': 'testmembertwo',
        'user_picture': '',
        'last_message': {
          'message': '&lt;dir=ltr&gt;hi&lt;/dir&gt; <span>STK-1</span> إزيك'
        },
        'last_message_time': '2026-12-28 09:10:00',
        'last_message_id': '413',
        'unread_count': 0,
      }, page),
    ];

    await t.pumpWidget(EasyLocalization(
      supportedLocales: const [Locale('ar', 'SA')],
      path: 'assets/translations',
      fallbackLocale: const Locale('ar', 'SA'),
      startLocale: const Locale('ar', 'SA'),
      child: Builder(builder: (context) {
        return RepaintBoundary(
          key: const ValueKey('frame'),
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: appTheme(context: context, isDark: false),
            locale: const Locale('ar', 'SA'),
            localizationsDelegates: context.localizationDelegates,
            supportedLocales: context.supportedLocales,
            home: Directionality(
              textDirection: ui.TextDirection.rtl,
              child: Scaffold(
                backgroundColor: Theme.of(context).colorScheme.surface,
                appBar: AppBar(title: Text(tr('Page messages'))),
                body: ListView(children: [
                  for (final r in rows)
                    ConversationItem(
                      conversation: r,
                      routeUser: {
                        'page_id': page.id,
                        'page_name': page.name,
                        'user_id': r['user_id'],
                        'user_fullname': r['name'],
                        'user_picture': r['picture'],
                      },
                    ),
                ]),
              ),
            ),
          ),
        );
      }),
    ));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 250)));
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 60));
    }
    expect(find.text('Call Test'), findsWidgets);
    expect(find.text('Test Member Two'), findsWidgets);
    expect(find.textContaining('STK-1'), findsWidgets);
    final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('frame')));
    await t.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2.0);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await File('/downloads/page_inbox_light.png').writeAsBytes(bytes!.buffer.asUint8List());
    });
  });
}
