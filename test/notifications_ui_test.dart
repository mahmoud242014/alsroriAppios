import 'support/exception_drain.dart';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:network_image_mock/network_image_mock.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:alsrori_app/common/themes.dart';
import 'package:timeago_flutter/timeago_flutter.dart' as timeago;
import 'package:alsrori_app/utilities/timeago_locale/languages/ar.dart';
import 'package:alsrori_app/screens/notifications/notifications_screen.dart';

final Map<String, MemoryImage> imgs = {};
Widget photo(String url, double size) => Image(image: imgs['p/${url.hashCode % 4}']!, fit: BoxFit.cover, width: size, height: size);

void drain(WidgetTester t) => drainExceptions(t);

/// A fixed age relative to the run clock (30 h reads "a day" for the whole window), so the
/// golden does not drift as the wall clock moves. The old fixed 2026-11-28 date did.
String _dayAgo() => DateTime.now().toUtc().subtract(const Duration(hours: 30)).toString().split('.').first;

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
    final mi = '${Platform.environment['HOME']}/alsrori/flutter335/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf';
    await (FontLoader('MaterialIcons')..addFont(File(mi).readAsBytes().then(tj))).load();
  });

  testWidgets('notifications list: Arabic, 320 px, dark + light, taps', (t) async {
    await t.runAsync(() async {
      for (var i = 0; i < 4; i++) {
        imgs['p/$i'] = MemoryImage(await File('test/fixtures/photo$i.jpg').readAsBytes());
      }
    });
    t.view.physicalSize = const Size(960, 1700);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    Map<String, dynamic> n(String a, String name, String msg, String url, {String seen = '0', String nodeType = 'post', String? time}) =>
        {'action': a, 'name': name, 'message': msg, 'url': url, 'seen': seen, 'node_type': nodeType, 'time': time ?? _dayAgo(), 'user_picture': 'u/$name'};
    final items = [
      n('react_love', 'سارة علي', 'تفاعل مع مشاركتك', 'https://x.test/posts/28'),
      n('comment', 'محمود سعيد', 'علّق على مشاركتك', 'https://x.test/posts/24?notify_id=comment_3'),
      n('chat_message', 'ندى خالد', 'أرسل لك رسالة: "مرحبا"', 'https://x.test/messages/3', nodeType: ''),
      n('react_story', 'عمر حسن', 'تفاعل مع قصتك (أحببته)', 'https://x.test/?story_id=41', nodeType: 'story'),
      n('friend_add', 'هبة منصور', 'أرسل لك طلب صداقة', 'https://x.test/heba', nodeType: '', seen: '1'),
      n('share', 'يوسف أحمد', 'شارك منشورك', 'https://x.test/posts/9', seen: '1'),
      n('pending_user', 'متجر الصرورية', 'قيد الانتظار يحتاج إلى موافقتك', 'https://x.test/admincp/users/pending', nodeType: '', seen: '1'),
    ];
    final opened = <String>[];
    var dark = false;
    late void Function(void Function()) setTop;
    await t.pumpWidget(EasyLocalization(
      supportedLocales: const [Locale('ar', 'SA')],
      path: 'assets/translations',
      fallbackLocale: const Locale('ar', 'SA'),
      startLocale: const Locale('ar', 'SA'),
      child: Builder(builder: (context) => StatefulBuilder(builder: (context, set) {
        setTop = set;
        return MaterialApp(
          debugShowCheckedModeBanner: false,
          locale: context.locale,
          supportedLocales: context.supportedLocales,
          localizationsDelegates: context.localizationDelegates,
          theme: appTheme(context: context),
          darkTheme: appTheme(context: context, isDark: true),
          themeMode: dark ? ThemeMode.dark : ThemeMode.light,
          home: Scaffold(
            appBar: AppBar(title: const Text('الإشعارات', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 26))),
            body: NotificationsList(items: items, imageBuilder: photo, onOpen: (m) => opened.add(m['action'].toString())),
          ),
        );
      })),
    ));
    await t.runAsync(() => Future.delayed(const Duration(milliseconds: 300)));
    await t.pump(const Duration(milliseconds: 100));
    for (final d in [false, true]) {
      dark = d;
      setTop(() {});
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      await t.pump(const Duration(milliseconds: 400));
      await t.runAsync(() async {
        for (final i in imgs.values) {
          await precacheImage(i, t.element(find.byType(Scaffold)));
        }
      });
      await t.pump();
      drain(t);
      expect(find.text('جديد'), findsOneWidget);
      expect(find.text('سابقاً'), findsOneWidget);
      expect(find.byKey(const ValueKey('unread-dot')), findsNWidgets(4));
      await expectLater(find.byType(Scaffold), matchesGoldenFile('goldens/notifications_${d ? 'dark' : 'light'}_ar_320.png'));
    }
    await t.tap(find.textContaining('سارة علي'));
    await t.tap(find.textContaining('ندى خالد'));
    expect(opened, ['react_love', 'chat_message']);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 11));
    drain(t);
  });
}
