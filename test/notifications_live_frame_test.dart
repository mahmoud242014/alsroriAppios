import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:network_image_mock/network_image_mock.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/common/themes.dart';
import 'package:alsrori_app/providers/feed_provider.dart';
import 'package:alsrori_app/providers/identity_provider.dart';
import 'package:alsrori_app/screens/main/main_screen.dart' show FloatingDock;
import 'package:alsrori_app/screens/notifications/notifications_screen.dart';
import 'package:alsrori_app/utilities/functions.dart' show sendAPIRequest;
import 'package:alsrori_app/providers/page_unread_provider.dart' show unreadForPage;
import 'package:alsrori_app/utilities/managed_pages.dart';
import 'package:alsrori_app/utilities/page_unread.dart';

import 'support/app_fonts.dart';

/// The notification the site put in the bell for account 227 (row 1685, page 13, conversation 67),
/// asked for by the app's own request code against the live site, then drawn by the app's own
/// screens. Nothing here is a fixture: the rows come from the answer below, saved next to the shot.
void main() {
  setUpAll(() async {
    await loadAppFonts();
    await loadIconFont();
    /* the image cache asks for a temporary directory; the test host has no plugin for it */
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'),
            (call) async => Directory.systemTemp.path);
  });

  Future<void> shot(WidgetTester t, Widget screen, String path,
      {List<Override> overrides = const <Override>[],
      Size size = const Size(1170, 1400),
      String speakingPage = ''}) async {
    /* the screen reads the id from the app's own identity mirror; set it before the tree is built */
    activePageId = speakingPage;
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 3.0;
    addTearDown(t.view.reset);
    await t.pumpWidget(ProviderScope(
      overrides: overrides,
      child: EasyLocalization(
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
              /* keyed per shot: a rebuilt screen must not keep the previous identity's state */
              home: Directionality(
                textDirection: ui.TextDirection.rtl,
                child: KeyedSubtree(key: ValueKey('$path-$speakingPage'), child: screen),
              ),
            ),
          );
        }),
      ),
    ));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 250)));
    for (var i = 0; i < 8; i++) {
      await t.pump(const Duration(milliseconds: 80));
    }
    final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('frame')));
    await t.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2.0);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await File(path).writeAsBytes(bytes!.buffer.asUint8List());
    });
  }

  testWidgets('the app asks the live site for its notifications and sees row 1685', (t) async {
    final tokenFile = File('/tmp/live_token_227.txt');
    if (!tokenFile.existsSync()) {
      markTestSkipped('no live token on this machine');
      return;
    }
    SharedPreferences.setMockInitialValues({
      'x-auth-token': tokenFile.readAsStringSync().trim(),
      'x-lang': 'ar',
    });
    late Map<String, dynamic> live;
    /* flutter_test answers every request with 400 of its own; the live site is asked for real, and
       only for the length of this call, so the shots below still use the test's own image client */
    final savedOverrides = HttpOverrides.current;
    await t.runAsync(() async {
      HttpOverrides.global = null;
      try {
        live = await sendAPIRequest('feed/notifications');
      } finally {
        HttpOverrides.global = savedOverrides;
      }
    });
    File('/downloads/app_live_notifications_227.json')
        .writeAsStringSync(const JsonEncoder.withIndent(' ').convert(live));
    expect(live['statusCode'], 200, reason: 'the site answered the app\'s own request');
    final body = Map<String, dynamic>.from(live['body'] as Map);
    final rows = List<dynamic>.from(body['data'] as List);
    final row = rows.firstWhere((r) => '${r['notification_id']}' == '1685');
    expect(row['seen'].toString(), '0');
    expect('${row['node_url']}', '67');
    /* the site's fix: the row names the page it belongs to, and the sender's page separately */
    expect('${row['page_id']}', '13', reason: 'page_id on the row is the notification\'s page');
    expect('${row['notification_page_id']}', '13');
    expect(row['page_picture'], isA<String>());
    final pageUnread = List<dynamic>.from(body['page_unread'] as List);
    expect(pageUnread.any((p) => '${p['page_id']}' == '13' && '${p['unread']}' == '1'), isTrue,
        reason: 'page 13 has one unread row waiting');
    activePageId = '';
  });

  Map<String, dynamic> liveBody() =>
      Map<String, dynamic>.from((jsonDecode(
              File('/downloads/app_live_notifications_227.json').readAsStringSync()) as Map)['body']
          as Map);

  test('the page unread parser reads the live answer', () async {
    final saved = pageUnreadRequest;
    pageUnreadRequest = () async => {'statusCode': 200, 'body': liveBody()};
    addTearDown(() => pageUnreadRequest = saved);
    final r = await loadPageUnread();
    expect(r.total, 1, reason: 'page_unread_total in the live answer');
    expect(r.pages.single.pageId, '13');
    expect(unreadForPage(r, '13'), 1, reason: 'page 13 has one row waiting');
    expect(unreadForPage(r, ''), 0, reason: 'the person has no page badge');
    expect(bellBadge(personCounter: '0', pageUnread: unreadForPage(r, '13'), activePage: '13'), '1');
    expect(bellBadge(personCounter: '0', pageUnread: unreadForPage(r, ''), activePage: ''), '0');
  });

  /* one test, three shots: each shot rebuilds the whole app, and a screen left mounted between
     tests is what left the second one blank */
  testWidgets('the app draws the site\'s own notification, and the bell follows the page', (t) async {
    final rows = List<dynamic>.from(liveBody()['data'] as List);

    final overrides = [notificationsProvider.overrideWith((ref) async => rows)];
    await mockNetworkImagesFor(() => shot(
        t, const NotificationsRoot(), '/downloads/notifications_live_person.png',
        overrides: overrides));
    /* the row belongs to page 13 now, so it is not the person's: the person's list stays whole and
       empty, and never shows a page's row under the person's name */
    expect(find.textContaining('رسالة تانية للتطبيق'), findsNothing,
        reason: 'a page row is not the person\'s row');
    expect(find.text('لا توجد إشعارات'), findsWidgets, reason: 'the list still renders');

    await mockNetworkImagesFor(() => shot(
        t, const NotificationsRoot(), '/downloads/notifications_live_page13.png',
        overrides: overrides,
        speakingPage: '13'));
    /* the page speaks and the row carries page_id 13, so the page's own list shows it */
    expect(find.textContaining('رسالة تانية للتطبيق'), findsWidgets);

    final pages = List<dynamic>.from(liveBody()['page_unread'] as List);
    final page13 = pages.firstWhere((p) => '${p['page_id']}' == '13');
    /* the person's own counter is 0 while page 13 has one row waiting: the badge follows the page */
    final badge = bellBadge(
        personCounter: '0', pageUnread: int.parse('${page13['unread']}'), activePage: '13');
    expect(badge, '1');
    await shot(
      t,
      Scaffold(
        body: Align(
          alignment: Alignment.bottomCenter,
          child: FloatingDock(
            activeIndex: 2,
            onSelect: (_) {},
            avatarUrl: null,
            messagesCounter: '0',
            notificationsCounter: badge,
          ),
        ),
      ),
      '/downloads/bell_page13_live.png',
      size: const Size(1170, 420),
      overrides: overrides,
      speakingPage: '13',
    );
    expect(find.text('1'), findsWidgets, reason: 'the bell carries page 13\'s unread');
    activePageId = '';
  });
}
