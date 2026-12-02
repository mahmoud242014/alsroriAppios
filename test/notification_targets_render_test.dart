// Renders for the notification deep-link batch (Gap A + photo resolve): each
// scenario taps a real notification row and captures the screen it opens.
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:network_image_mock/network_image_mock.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:alsrori_app/providers/feed_provider.dart';
import 'package:alsrori_app/screens/feed/account_overview_screens.dart';
import 'package:alsrori_app/screens/feed/affiliates_screen.dart';
import 'package:alsrori_app/screens/feed/explore_screen.dart';
import 'package:alsrori_app/screens/feed/forums_screen.dart';
import 'package:alsrori_app/screens/feed/merits_screen.dart';
import 'package:alsrori_app/screens/feed/points_screen.dart';
import 'package:alsrori_app/screens/feed/post_detail_screen.dart';
import 'package:alsrori_app/screens/notifications/notifications_screen.dart';

/// easy_localization's RootBundleAssetLoader only completes for the first
/// EasyLocalization instance in a test process; same disk loader as the other
/// render tests.
class _DiskAssetLoader extends AssetLoader {
  const _DiskAssetLoader();

  @override
  Future<Map<String, dynamic>?> load(String path, Locale locale) async {
    final code = (locale.countryCode == null || locale.countryCode!.isEmpty)
        ? locale.languageCode
        : '${locale.languageCode}-${locale.countryCode}';
    final raw = await File('$path/$code.json').readAsString();
    return Map<String, dynamic>.from(jsonDecode(raw) as Map);
  }
}

Map<String, dynamic> n(String action, String name, String url, {String nodeType = 'post'}) =>
    {'action': action, 'name': name, 'message': 'x', 'url': url, 'seen': '0', 'node_type': nodeType, 'time': '2026-12-02 17:31:27', 'user_picture': ''};

class _P extends RouteInformationParser<int> {
  @override
  Future<int> parseRouteInformation(RouteInformation r) async => 0;
}

class _D extends RouterDelegate<int> with ChangeNotifier, PopNavigatorRouterDelegateMixin<int> {
  @override
  final navigatorKey = GlobalKey<NavigatorState>();
  @override
  Widget build(BuildContext context) => Navigator(
        key: navigatorKey,
        pages: const [MaterialPage(child: NotificationsScreen())],
        onDidRemovePage: (_) {},
      );
  @override
  Future<void> setNewRoutePath(int c) async {}
}

void main() {
  setUpAll(() async {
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

  testWidgets('tap each new notification type, capture the screen it opens', (t) async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => Directory.systemTemp.createTempSync().path,
    );
    t.view.physicalSize = const Size(960, 2200);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);

    debugPostLoader = (id) async => {
          'post_id': id, 'post_type': 'text', 'privacy': 'public', 'time': '2026-12-02 17:31:27',
          'text_plain': 'post body $id', 'post_author_name': 'Author $id', 'post_author_picture': '',
          'reactions_total_count': 2, 'comments': '1', 'shares': '0', 'photos': [],
        };
    debugNotificationsApi = (endpoint, q) async {
      if (endpoint == 'feed/photo/resolve') {
        return {'statusCode': 200, 'body': {'data': {'photo_id': '3', 'image': 'https://example.com/p3.jpg', 'post_id': '51', 'comment_id': null}}};
      }
      return {'statusCode': 404, 'body': {}};
    };
    debugForumsApi = (endpoint, q) async => {'statusCode': 200, 'body': {'data': {'thread': {'title': 'موضوع ترحيب', 'author_name': 'الإدارة', 'text_plain': 'أول موضوع'}, 'replies': [{'author_name': 'U1', 'text_plain': 'أول رد'}], 'has_more': false}}};
    final origMerits = meritsFetcher;
    final origAffiliates = affiliatesFetcher;
    meritsFetcher = (q) async => {'statusCode': 200, 'body': {'data': {'balance': {'max': 10, 'sent': 3, 'remaining': 7, 'received': 2}, 'cycle': {'start_date': '2026-11-01', 'end_date': '2026-11-30'}, 'categories': [], 'top_users': [], 'ranking': []}}};
    affiliatesFetcher = (o) async => {'statusCode': 200, 'body': {'data': {'link': 'https://x.test/?ref=a', 'balance': 12.5, 'balance_formatted': 'ج12.50', 'type': 'registration', 'payment_type': 'fixed', 'levels': [], 'affiliates': []}, 'has_more': false}};
    debugCampaignsLoader = () async => {'campaigns': [{'campaign_id': 7, 'campaign_title': 'حملة تجريبية', 'campaign_is_active': true}], 'wallet_balance_formatted': 'ج10.00'};
    addTearDown(() {
      debugPostLoader = null;
      debugNotificationsApi = null;
      debugForumsApi = null;
      meritsFetcher = origMerits;
      affiliatesFetcher = origAffiliates;
      debugCampaignsLoader = null;
    });

    final items = [
      n('react_like', 'P', 'https://x.test/photos/3', nodeType: 'photo'),
      n('money_sent', 'W', 'https://x.test/wallet'),
      n('merit_sent', 'M', 'https://x.test'),
      n('forum_reply', 'F', 'https://x.test/forums/thread/12'),
      n('points_withdrawal_approved', 'PT', 'https://x.test/settings/points/payments'),
      n('affiliates_withdrawal_declined', 'AF', 'https://x.test/settings/affiliates/payments'),
      n('ads_campaign_approved', 'AD', 'https://x.test/ads'),
    ];

    // Offline mocks: CachedNetworkImage (cache_manager) escapes the
    // mockNetworkImagesFor zone and its fetch always fails here. The golden
    // shows the layout with an empty avatar circle, so swallow only those
    // image-resource errors for this test.
    final prevOnError = FlutterError.onError;
    FlutterError.onError = (details) {
      if (details.library == 'image resource service') return;
      prevOnError?.call(details);
    };
    addTearDown(() => FlutterError.onError = prevOnError);
    await mockNetworkImagesFor(() async {
      await t.pumpWidget(EasyLocalization(
        supportedLocales: const [Locale('ar', 'SA')],
        path: 'assets/translations',
        assetLoader: const _DiskAssetLoader(),
        fallbackLocale: const Locale('ar', 'SA'),
        startLocale: const Locale('ar', 'SA'),
        child: Builder(
          builder: (context) => ProviderScope(
            overrides: [
              notificationsProvider.overrideWith((ref) async => items),
              postCommentsProvider('51').overrideWith((ref) async => []),
              walletProvider.overrideWith((ref) async => <String, dynamic>{
                    'wallet_enabled': true, 'balance': 928.5, 'balance_formatted': 'ج928.50', 'pin_set': true,
                    'transfer': {'enabled': true, 'max': 5, 'max_formatted': 'ج5.00'},
                    'convert_sources': const [], 'transactions': const [], 'points_log': const [],
                  }),
              pointsProvider.overrideWith((ref) async => <String, dynamic>{
                    'points': 150187, 'points_per_currency': 100, 'money_value': 1501.87, 'money_value_formatted': 'ج1,501.87',
                    'daily_limit': 1000, 'remaining_today': 945, 'rules': const [], 'transfer_to_wallet': true,
                    'withdraw': const {'enabled': false}, 'withdrawals': const [], 'transactions': const [],
                  }),
            ],
            child: MaterialApp.router(
              locale: context.locale,
              supportedLocales: context.supportedLocales,
              localizationsDelegates: context.localizationDelegates,
              theme: ThemeData(fontFamily: 'Tajawal', useMaterial3: true, colorSchemeSeed: Colors.indigo),
              darkTheme: ThemeData(brightness: Brightness.dark, fontFamily: 'Tajawal', useMaterial3: true, colorSchemeSeed: Colors.indigo),
              themeMode: ThemeMode.dark,
              debugShowCheckedModeBanner: false,
              routerConfig: RouterConfig(
                routeInformationProvider: PlatformRouteInformationProvider(initialRouteInformation: RouteInformation(uri: Uri.parse('/'))),
                routeInformationParser: _P(),
                routerDelegate: _D(),
                backButtonDispatcher: RootBackButtonDispatcher(),
              ),
            ),
          ),
        ),
      ));
      // Real-time polling only until the list appears (no images load yet);
      // after that plain pumps keep everything in fake time so the final
      // flush can clear pending timers (cache_manager retries).
      Future<void> settle() async {
        for (var k = 0; k < 100 && find.byType(NotificationsScreen).evaluate().isEmpty; k++) {
          await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
          await t.pump(const Duration(milliseconds: 50));
        }
        await t.pump(const Duration(milliseconds: 500));
        await t.pump(const Duration(milliseconds: 500));
      }

      await settle();
      await settle();
      expect(find.byKey(const ValueKey('unread-dot')), findsNWidgets(7));

      final scenarios = <List<String>>[
        ['P x', 'notif_target_post_from_photo_ar_320_dark'],
        ['W x', 'notif_target_wallet_ar_320_dark'],
        ['M x', 'notif_target_merits_ar_320_dark'],
        ['F x', 'notif_target_forum_ar_320_dark'],
        ['PT x', 'notif_target_points_ar_320_dark'],
        ['AF x', 'notif_target_affiliates_ar_320_dark'],
        ['AD x', 'notif_target_campaigns_ar_320_dark'],
      ];
      for (final s in scenarios) {
        await t.tap(find.textContaining(s[0]).first);
        await settle();
        await settle();
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/${s[1]}.png'));
        notificationsNavigatorKey.currentState!.pop();
        await settle();
      }
      // Flush fake-time timers (image retries) against an empty tree, then
      // swallow any late image-resource exception, like the flow test does.
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 11));
      t.takeException();
    });
  });
}
