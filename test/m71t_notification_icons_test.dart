import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timeago_flutter/timeago_flutter.dart' as timeago;

import 'package:alsrori_app/screens/notifications/notifications_screen.dart';
import 'package:alsrori_app/utilities/timeago_locale/languages/ar.dart';

/* The notification list at a phone width, one row per type the site sends, plus the mapping
   itself. The rows use the app's own placeholder circle (no photos), the same as a real account
   whose actors have no picture. Fixtures only: no network, no site call. */

String _ago(int minutes) =>
    DateTime.now().toUtc().subtract(Duration(minutes: minutes)).toString().split('.').first;

Map<String, dynamic> row(String action, String name, String msg,
        {String seen = '0', String nodeType = 'post', int minutes = 44}) =>
    {
      'id': '${action}_$name',
      'action': action,
      'name': name,
      'message': msg,
      'url': 'https://alsrori.com/posts/1',
      'seen': seen,
      'node_type': nodeType,
      'time': _ago(minutes),
      'user_picture': '',
    };

/// One row per type. The names are the actions the site sends (read off his own list and the
/// site's notification actions), not invented ones.
final List<Map<String, dynamic>> rows = [
  row('react_love', 'سارة علي', 'تفاعل مع مشاركتك', minutes: 2),
  row('comment', 'محمود سعيد', 'علّق على مشاركتك', minutes: 5),
  row('mention', 'ندى خالد', 'أشار إليك في تعليق', minutes: 9),
  row('share', 'يوسف أحمد', 'شارك منشورك', minutes: 12),
  row('follow', 'هبة منصور', 'بدأ متابعتك', minutes: 16),
  row('friend_add', 'عمر حسن', 'أرسل لك طلب صداقة', minutes: 20),
  row('video_converted', 'النظام', 'تم تحويل الفيديو الخاص بك', minutes: 43),
  row('wallet_pin_reset_approved', 'النظام', 'تمت الموافقة على طلب إعادة تعيين رمز المحفظة', minutes: 50),
  row('ads_campaign_approved', 'النظام', 'تمت الموافقة على حملتك الإعلانية', minutes: 55),
  row('market_order', 'متجر الصرورية', 'طلب جديد على منتجك', minutes: 60),
  row('forum_reply', 'منتدى الصرورية', 'رد جديد في موضوعك', minutes: 70),
  row('merit_sent', 'سارة علي', 'منحتك وسامًا', minutes: 80),
  row('tip_sent', 'محمود سعيد', 'أرسل لك إكرامية', minutes: 90),
  row('support_ticket_updated', 'الدعم', 'تم تحديث تذكرتك', minutes: 100),
  row('profile_visit', 'هبة منصور', 'زار ملفك الشخصي', minutes: 110),
  row('verification_request_approved', 'النظام', 'تم توثيق حسابك', minutes: 120),
  row('group_join', 'مجموعة الصرورية', 'انضم إلى مجموعتك', minutes: 130),
  row('points_withdrawal_approved', 'النظام', 'تمت الموافقة على سحب نقاطك', minutes: 140),
  row('unknown_thing', 'النظام', 'شيء لم يعرفه التطبيق', minutes: 150),
];

void main() {
  setUpAll(() async {
    timeago.setLocaleMessages('ar', ArabicTimeagoMessages());
    SharedPreferences.setMockInitialValues({});
    TestWidgetsFlutterBinding.ensureInitialized();
    await EasyLocalization.ensureInitialized();
    ByteData tj(List<int> b) => ByteData.sublistView(Uint8List.fromList(b));
    await (FontLoader('Tajawal')
          ..addFont(File('assets/fonts/Tajawal/Tajawal-Regular.ttf').readAsBytes().then(tj))
          ..addFont(File('assets/fonts/Tajawal/Tajawal-Bold.ttf').readAsBytes().then(tj)))
        .load();
    final mi =
        '${Platform.environment['HOME']}/alsrori/flutter335/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf';
    await (FontLoader('MaterialIcons')..addFont(File(mi).readAsBytes().then(tj))).load();
  });


  test('every notification type the site sends maps to its own icon, and an unknown one to the bell', () {
    /* The right-hand side is the badge the row draws. Two types may share an icon only when they
       are the same event on a different node (a post comment and a photo comment), which is why
       the check below is per family, not per string. */
    const expected = <String, IconData>{
      'react_love': Icons.favorite,
      'react_haha': Icons.sentiment_very_satisfied,
      'react_wow': Icons.sentiment_neutral,
      'react_sad': Icons.sentiment_dissatisfied,
      'react_angry': Icons.mood_bad,
      'react_care': Icons.volunteer_activism,
      'react_story': Icons.auto_stories,
      'comment': Icons.chat_bubble,
      'post_comment': Icons.chat_bubble,
      'photo_comment': Icons.chat_bubble,
      'reply': Icons.chat_bubble,
      'post_reply': Icons.reply,
      'photo_reply': Icons.reply,
      'mention': Icons.alternate_email,
      'share': Icons.share,
      'chat_message': Icons.mail,
      'story_reply': Icons.mail,
      'friend_add': Icons.person_add,
      'friend_accept': Icons.person_add,
      'follow': Icons.rss_feed,
      'subscribe_user': Icons.rss_feed,
      'poke': Icons.waving_hand,
      'gift': Icons.card_giftcard,
      'video_converted': Icons.videocam,
      'wallet_pin_reset_approved': Icons.key,
      'wallet_withdrawal_approved': Icons.account_balance_wallet,
      'points_withdrawal_approved': Icons.stars,
      'money_sent': Icons.payments,
      'tip_sent': Icons.paid,
      'ads_campaign_approved': Icons.campaign,
      'verification_request_approved': Icons.verified,
      'market_order': Icons.shopping_bag,
      'forum_reply': Icons.forum,
      'merit_sent': Icons.military_tech,
      'merits_reminder': Icons.military_tech,
      'support_ticket_updated': Icons.support_agent,
      'profile_visit': Icons.visibility,
      'pending_user': Icons.hourglass_top,
      'group_join': Icons.group_add,
      'page_invitation': Icons.flag,
      'event_invitation': Icons.event,
    };
    expected.forEach((action, icon) {
      expect(notificationStyle({'action': action}).icon, icon, reason: action);
    });
    /* the families are distinct: a list of mixed types is not a column of the same badge */
    final families = <String, IconData>{
      'reaction': Icons.favorite,
      'comment': Icons.chat_bubble,
      'reply': Icons.reply,
      'mention': Icons.alternate_email,
      'share': Icons.share,
      'message': Icons.mail,
      'friend': Icons.person_add,
      'follow': Icons.rss_feed,
      'poke': Icons.waving_hand,
      'gift': Icons.card_giftcard,
      'video': Icons.videocam,
      'wallet pin': Icons.key,
      'wallet': Icons.account_balance_wallet,
      'points': Icons.stars,
      'money': Icons.payments,
      'tip': Icons.paid,
      'ads': Icons.campaign,
      'verification': Icons.verified,
      'market': Icons.shopping_bag,
      'forum': Icons.forum,
      'merit': Icons.military_tech,
      'support': Icons.support_agent,
      'visit': Icons.visibility,
      'pending user': Icons.hourglass_top,
      'group': Icons.group_add,
      'page': Icons.flag,
      'event': Icons.event,
      'story': Icons.auto_stories,
      'reaction wow': Icons.sentiment_neutral,
      'reaction sad': Icons.sentiment_dissatisfied,
      'reaction angry': Icons.mood_bad,
      'reaction care': Icons.volunteer_activism,
      'reaction haha': Icons.sentiment_very_satisfied,
    };
    expect(families.values.toSet().length, families.length,
        reason: 'each family draws a different badge');
    /* an action the app does not know still gets a badge, never a blank */
    expect(notificationStyle({'action': 'something_new_from_the_site'}).icon, Icons.notifications);
    expect(notificationStyle({}).icon, Icons.notifications);
  });

  testWidgets('the notification list at a phone width shows a distinct badge per type', (t) async {
    t.view.physicalSize = const Size(1080, 5400);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(EasyLocalization(
      supportedLocales: const [Locale('ar', 'SA')],
      path: 'assets/translations',
      fallbackLocale: const Locale('ar', 'SA'),
      startLocale: const Locale('ar', 'SA'),
      child: Builder(
        builder: (context) => MaterialApp(
          debugShowCheckedModeBanner: false,
          locale: context.locale,
          supportedLocales: context.supportedLocales,
          localizationsDelegates: context.localizationDelegates,
          theme: ThemeData(fontFamily: 'Tajawal', useMaterial3: false),
          home: Scaffold(
            appBar: AppBar(
                title: const Text('الإشعارات',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 26))),
            body: NotificationsList(items: rows, onOpen: (_) {}),
          ),
        ),
      ),
    ));
    await t.runAsync(() => Future.delayed(const Duration(milliseconds: 300)));
    await t.pump(const Duration(milliseconds: 100));
    for (var i = 0; i < 4; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    dynamic ex;
    while ((ex = t.takeException()) != null) {
      if (!ex.toString().contains('MissingPluginException')) throw ex;
    }
    expect(find.textContaining('سارة علي'), findsWidgets, reason: 'the list rendered its rows');
    /* every row draws its own badge, so the list is not a column of identical bells */
    for (final action in rows.map((r) => r['action'] as String)) {
      final icon = notificationStyle({'action': action}).icon;
      expect(find.byIcon(icon), findsWidgets, reason: 'the badge for $action is on screen');
    }
    final badges = {for (final r in rows) notificationStyle({'action': r['action']}).icon};
    expect(badges.length, rows.length,
        reason: 'nineteen rows, nineteen different badges: no two types look alike');
    /* the picture is a local visual check: run with --update-goldens and the tag you want */
    final tag = Platform.environment['GOLDEN_TAG'] ?? 'notif_types_360';
    if (File('test/goldens/$tag.png').existsSync() || Platform.environment['GOLDEN_TAG'] != null) {
      await expectLater(find.byType(Scaffold), matchesGoldenFile('goldens/$tag.png'));
    }
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 11));
  });
}
