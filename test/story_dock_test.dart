import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:network_image_mock/network_image_mock.dart';
import 'package:alsrori_app/providers/feed_provider.dart';
import 'package:alsrori_app/screens/feed/story_viewer_screen.dart';
import 'package:alsrori_app/screens/feed/money_gifts.dart' show moneyStatusFetcher;
import 'package:alsrori_app/widgets/root_dock_overlay.dart';
import 'package:alsrori_app/providers/system_provider.dart';
import 'package:alsrori_app/screens/conversation/components/chat_composer.dart';

Map group(String name) => {
      'name': name,
      'photo': 'https://example.com/avatar.jpg',
      'is_me': false,
      'items': [
        {'type': 'video', 'src': '', 'linkText': 'cap $name', 'media_id': 1},
        {'type': 'video', 'src': '', 'media_id': 2},
      ],
    };

const ad = {
  'advertiser_name': 'متجر الصرورية',
  'title': 'عرض خاص على جميع المنتجات هذا الأسبوع',
  'cta': 'تسوق الآن',
};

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

  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => Directory.systemTemp.createTempSync().path,
    );
  });

  bool chatActive = false;
  /* the real decision: the overlay dock is drawn over a chat and chat info only, so a story (and a
     reel, through mediaRouteOnScreen) shows none */
  Widget app(Widget child, {bool dark = false, String topRoute = 'ConversationRoute'}) {
    return ProviderScope(
      overrides: [systemProvider.overrideWithValue({'chat_photos_enabled': '1', 'chat_voice_notes_enabled': '1', 'chat_typing_enabled': '0'})],
      child: EasyLocalization(
        supportedLocales: const [Locale('ar', 'SA')],
        path: 'assets/translations',
        fallbackLocale: const Locale('ar', 'SA'),
        startLocale: const Locale('ar', 'SA'),
        child: Builder(
            builder: (context) => MaterialApp(
                  locale: context.locale,
                  supportedLocales: context.supportedLocales,
                  localizationsDelegates: context.localizationDelegates,
                  theme: ThemeData(fontFamily: 'Tajawal'),
                  darkTheme: ThemeData(brightness: Brightness.dark, fontFamily: 'Tajawal'),
                  themeMode: dark ? ThemeMode.dark : ThemeMode.light,
                  home: child,
                  builder: (context, c) => RootDockOverlay(
                      listenable: ValueNotifier(0),
                      showOn: () => dockOverlayShows(topRoute, DockRouteSignal()),
                      activeIndex: () => chatActive ? 1 : null,
                      user: const {'user_live_messages_counter': '2', 'user_live_notifications_counter': '0'},
                      child: c!),
                )),
      ),
    );
  }

  testWidgets('story viewer fills the screen with no dock over it, Arabic 320 px', (t) async {
    final savedMoney = moneyStatusFetcher;
    moneyStatusFetcher = (p) async => {'statusCode': 200, 'body': {'data': {'story_reply_app_enabled': 1}}};
    addTearDown(() => moneyStatusFetcher = savedMoney);
    t.view.physicalSize = const Size(960, 1700);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await mockNetworkImagesFor(() async {
      await t.pumpWidget(app(StoryViewerScreen(initialGroup: 0, groups: [group('A'), group('B')]),
          topRoute: 'StoryViewerRoute'));
      await settle(t);
      /* M71-P: the dock is not drawn over a full-screen story at all */
      expect(find.byKey(const ValueKey('dock-home')), findsNothing,
          reason: 'a story fills the screen: no floating bar over it');
      final screen = t.getSize(find.byType(MaterialApp));
      final viewer = t.getSize(find.byType(StoryViewerScreen));
      expect(viewer.height, screen.height, reason: 'the viewer is edge to edge: $viewer vs $screen');
      expect(find.text('cap A'), findsOneWidget);
      await t.pumpWidget(app(const SizedBox()));

      chatActive = true;
      await t.pumpWidget(app(Scaffold(
        appBar: AppBar(title: const Text('محادثة')),
        body: Column(children: const [Expanded(child: Center(child: Text('الرسائل'))), ChatComposer(conversationId: '1', conversation: {'conversation_id': '1'}, user: {})]),
      )));
      await settle(t);
      expect(find.byKey(const ValueKey('dock-home')), findsOneWidget);
      final composerBottom = t.getBottomLeft(find.descendant(of: find.byType(ChatComposer), matching: find.byType(TextField))).dy;
      final dockTop2 = t.getTopLeft(find.byKey(const ValueKey('dock-home'))).dy;
      expect(t.widget<Semantics>(find.ancestor(of: find.byKey(const ValueKey('dock-chats')), matching: find.byType(Semantics)).first).properties.selected, true);
      expect(composerBottom <= dockTop2, true, reason: 'composer input $composerBottom must be above bar $dockTop2');
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/chat_composer_with_dock_ar_320.png'));
      t.view.viewInsets = const FakeViewPadding(bottom: 900);
      await settle(t);
      expect(find.byKey(const ValueKey('dock-home')), findsNothing);
      t.view.resetViewInsets();
      await t.pumpWidget(app(const SizedBox()));
      await t.pump(const Duration(seconds: 11));
    });
  });
}

void _noop() {}

/// Bounded pumps: story pages show an endless image spinner, so pumpAndSettle never ends.
Future<void> settle(WidgetTester t) async {
  await t.runAsync(() => Future.delayed(const Duration(milliseconds: 150)));
  for (var i = 0; i < 8; i++) {
    await t.pump(const Duration(milliseconds: 100));
    dynamic ex;
    while ((ex = t.takeException()) != null) {
      final m = ex.toString();
      if (!m.contains('MissingPluginException') && !m.contains('Future<HttpClientRequest>')) throw ex;
    }
  }
}
