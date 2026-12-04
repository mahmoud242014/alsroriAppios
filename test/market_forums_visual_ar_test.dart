import 'support/exception_drain.dart';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:alsrori_app/providers/user_provider.dart';
import 'package:alsrori_app/screens/feed/forums_screen.dart';
import 'package:alsrori_app/screens/feed/market_browse_screen.dart';

// Local render of the market and forums screens in Arabic RTL at 320 px (no device proof).
Future<void> _loadFonts() async {
  final root = '${Platform.environment['HOME']}/alsrori/flutter335/bin/cache/artifacts/material_fonts';
  Future<ByteData> bd(String f) async => ByteData.sublistView(await File('$root/$f').readAsBytes());
  await (FontLoader('Roboto')
        ..addFont(bd('Roboto-Regular.ttf'))
        ..addFont(bd('Roboto-Medium.ttf'))
        ..addFont(bd('Roboto-Bold.ttf')))
      .load();
  Future<ByteData> tj(String f) async => ByteData.sublistView(await File('assets/fonts/Tajawal/$f').readAsBytes());
  await (FontLoader('Tajawal')..addFont(tj('Tajawal-Regular.ttf'))..addFont(tj('Tajawal-Bold.ttf'))).load();
  await (FontLoader('MaterialIcons')..addFont(bd('MaterialIcons-Regular.otf'))).load();
}

class _Disk extends AssetLoader {
  const _Disk();
  @override
  Future<Map<String, dynamic>?> load(String path, Locale locale) async => Map<String, dynamic>.from(
      jsonDecode(await File('$path/${locale.languageCode}-${locale.countryCode}.json').readAsString()) as Map);
}

class _U extends UserNotifier {
  @override
  Map<String, dynamic> build() => {'user_id': '1', 'user_fullname': 'Me', 'user_picture': ''};
}

Map<String, dynamic> ok(Map<String, dynamic> data) => {'statusCode': 200, 'body': {'status': 'success', 'data': data}};
Map<String, dynamic> okFlat(List data, {bool more = false}) =>
    {'statusCode': 200, 'body': {'status': 'success', 'data': data, 'has_more': more}};

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    TestWidgetsFlutterBinding.ensureInitialized();
    await EasyLocalization.ensureInitialized();
    await _loadFonts();
  });

  Future<void> open(WidgetTester t, Widget home, {double w = 320}) async {
    t.view.physicalSize = Size(w * 3, 740 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(EasyLocalization(
      supportedLocales: const [Locale('en', 'US'), Locale('ar', 'SA')],
      path: 'assets/translations',
      assetLoader: const _Disk(),
      fallbackLocale: const Locale('en', 'US'),
      startLocale: const Locale('ar', 'SA'),
      child: Builder(
          builder: (context) => ProviderScope(
                overrides: [userProvider.overrideWith(() => _U())],
                child: MaterialApp(
                    locale: context.locale,
                    supportedLocales: context.supportedLocales,
                    localizationsDelegates: context.localizationDelegates,
                    theme: ThemeData(fontFamily: 'Tajawal', useMaterial3: true),
                    home: home),
              )),
    ));
    for (var i = 0; i < 30; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 30)));
      await t.pump(const Duration(milliseconds: 50));
    }
    drainExceptions(t);
  }

  testWidgets('market browse: Arabic RTL at 320 with the filters open', (t) async {
    marketRequest = (params) async => {
          'statusCode': 200,
          'body': {
            'status': 'success',
            'data': [
              {
                'post_id': '7',
                'product': {
                  'name': 'دراجة هوائية جبلية بحالة ممتازة',
                  'price_formatted': '٩٠٠ ج.م',
                  'location': 'القاهرة الجديدة، التجمع الخامس',
                  'text': 'دراجة مستعملة استخدام خفيف'
                },
                'photos': const []
              }
            ],
            'has_more': true
          }
        };
    marketCategoriesRequest = () async => {
          'statusCode': 200,
          'body': {
            'status': 'success',
            'data': [
          {
            'category_id': 3,
            'category_name': 'مركبات',
            'parent_id': 0,
            'sub_categories': [
              {'category_id': 31, 'category_name': 'دراجات', 'parent_id': 3}
            ]
          }
            ]
          }
        };
    await open(t, const MarketBrowseScreen());
    expect(find.byKey(const Key('market_item_7')), findsOneWidget);
    await t.tap(find.byKey(const Key('market_filters_toggle')));
    await t.pump(const Duration(milliseconds: 300));
    await t.tap(find.byKey(const Key('market_category')));
    await t.pump(const Duration(milliseconds: 300));
    await t.tap(find.text('مركبات').last);
    await t.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('market_subcategory')), findsOneWidget);
    drainExceptions(t);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });

  testWidgets('forums search and thread: Arabic RTL at 320 with the menu and the forum picker', (t) async {
    debugForumsApi = (endpoint, q) async {
      if (endpoint == 'feed/forums/search') {
        return okFlat([
          {
            'reply_id': '21',
            'thread_id': '11',
            'thread_title': 'كيف أبدأ في تطوير التطبيقات؟',
            'snippet': 'سؤال طويل يحتاج إلى التفاف على أكثر من سطر في شاشة صغيرة',
            'time': 'أمس',
            'author_id': '2',
            'author_name': 'أحمد'
          }
        ]);
      }
      return ok({
        'thread': {
          'thread_id': '11',
          'title': 'كيف أبدأ في تطوير التطبيقات؟',
          'text_plain': 'نص الموضوع',
          'text_edit': 'نص الموضوع',
          'can_manage': 1,
          'author_id': '1',
          'author_name': 'أنا',
          'replies': '3',
          'views': '12'
        },
        'replies': const [],
        'has_more': false
      });
    };
    await open(t, const ForumSearchScreen(forums: const [
      {'forum_id': '3', 'forum_name': 'منتدى عام', 'depth': 0},
      {'forum_id': '31', 'forum_name': 'مساعدة', 'depth': 1},
    ]));
    await t.tap(find.byKey(const Key('forum_search_forum')));
    await t.pump(const Duration(milliseconds: 300));
    await t.tap(find.text('منتدى عام').last);
    await t.pump(const Duration(milliseconds: 400));
    await t.tap(find.descendant(of: find.byKey(const Key('forum_search_type')), matching: find.text('الردود')));
    await t.pump(const Duration(milliseconds: 400));
    await t.pump(const Duration(milliseconds: 400));
    expect(find.byKey(const Key('fs_reply_21')), findsOneWidget);
    drainExceptions(t);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));

    await open(t, const ThreadScreen(threadId: '11'));
    expect(find.byKey(const Key('forum-own-menu-thread_id-11')), findsOneWidget);
    drainExceptions(t);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
    debugForumsApi = null;
  });
}
