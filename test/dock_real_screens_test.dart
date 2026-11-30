import 'package:auto_route/auto_route.dart';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';
import 'package:alsrori_app/widgets/photo_gallery.dart';
import 'package:alsrori_app/screens/feed/videos_screen.dart';
import 'package:alsrori_app/screens/feed/reels_screen.dart';
import 'reels_lifecycle_test.dart' show FakePlayer;
import 'package:flutter_test/flutter_test.dart';
import 'package:alsrori_app/screens/main/main_screen.dart';
import 'package:alsrori_app/widgets/root_dock_overlay.dart';

/// Real auto_route stack + AutoTabsScaffold + FloatingDock + RootDockOverlay wired the way main.dart and
/// main_screen.dart wire them (same route names, same showOn/activeIndex rules, same shellTabs/dockSelect/
/// dockPopToMain globals). The pages are plain stand-ins, so this proves dock placement logic, not the real screens.

Future<Uint8List> _png() async {
  final rec = ui.PictureRecorder();
  final c = Canvas(rec);
  c.drawRect(const Rect.fromLTWH(0, 0, 40, 60), Paint()..color = const Color(0xFF3A7BD5));
  c.drawRect(const Rect.fromLTWH(0, 30, 40, 30), Paint()..color = const Color(0xFFE67E22));
  final img = await rec.endRecording().toImage(40, 60);
  return (await img.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
}

Widget Function(BuildContext) _open(Widget Function() w) =>
    (c) => Scaffold(body: Center(child: ElevatedButton(key: const Key('open'), onPressed: () => Navigator.of(c).push(MaterialPageRoute(builder: (_) => w())), child: const Text('chat page'))));

class RealRouter extends RootStackRouter {
  final Widget Function() make;
  RealRouter(this.make);
  @override
  RouteType get defaultRouteType => const RouteType.material();
  @override
  List<AutoRoute> get routes => [
        AutoRoute(page: PageInfo('MainRoute', builder: (_) => const Scaffold(body: Text('shell'))), initial: true),
        AutoRoute(page: PageInfo('ConversationRoute', builder: (_) => Builder(builder: _open(make)))),
      ];
}

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    TestWidgetsFlutterBinding.ensureInitialized();
    await EasyLocalization.ensureInitialized();
  });
  setUp(() {
    VideoPlayerPlatform.instance = FakePlayer();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => Directory.systemTemp.createTempSync().path,
    );
  });

  final cases = <String, Widget Function()>{
    'photo': () => PhotoGalleryScreen(urls: const ['a', 'b'], providerFor: (u) => MemoryImage(_pngBytes!)),
    'watch': () => const WatchScreen(post: {'post_id': '9', 'post_author_name': 'Ali', 'views': 3, 'text_plain': 'clip', 'video': {'source': 'https://example.invalid/v.mp4'}}),
    'reels': () => const ReelsScreen(),
  };

  for (final e in cases.entries) {
    testWidgets('real ${e.key} screen opened from a chat: no overlay dock over it, dock returns on the chat, pixels saved', (t) async {
      _pngBytes ??= await t.runAsync(_png);
      t.view.physicalSize = const Size(540, 1080);
      t.view.devicePixelRatio = 1.5;
      addTearDown(t.view.reset);
      final router = RealRouter(e.value);
      final signal = DockRouteSignal();
      final shot = GlobalKey();
      await t.pumpWidget(ProviderScope(
        child: EasyLocalization(
          supportedLocales: const [Locale('en', 'US')],
          path: 'assets/translations',
          assetLoader: const _Disk(),
          fallbackLocale: const Locale('en', 'US'),
          startLocale: const Locale('en', 'US'),
          child: Builder(
            builder: (context) => MaterialApp.router(
              locale: context.locale,
              supportedLocales: context.supportedLocales,
              localizationsDelegates: context.localizationDelegates,
              routerConfig: router.config(navigatorObservers: () => [signal]),
              builder: (context, child) {
                dockPopToMain = () {};
                return RepaintBoundary(
                  key: shot,
                  child: RootDockOverlay(
                    listenable: Listenable.merge([router, signal.tick]),
                    showOn: () => dockOverlayShows(router.topRoute.name, signal),
                    user: const {},
                    child: child ?? const SizedBox.shrink(),
                  ),
                );
              },
            ),
          ),
        ),
      ));
      for (var i = 0; i < 6; i++) {
        await t.runAsync(() => Future.delayed(const Duration(milliseconds: 100)));
        await t.pump(const Duration(milliseconds: 100));
      }
      router.push(const PageRouteInfo('ConversationRoute'));
      for (var i = 0; i < 6; i++) {
        await t.runAsync(() => Future.delayed(const Duration(milliseconds: 100)));
        await t.pump(const Duration(milliseconds: 100));
      }
      expect(find.byKey(const Key('open')), findsOneWidget, reason: 'chat stand-in shown');
      expect(find.byType(FloatingDock), findsOneWidget, reason: 'dock over the chat');
      await t.tap(find.byKey(const Key('open')));
      for (var i = 0; i < 8; i++) {
        await t.runAsync(() => Future.delayed(const Duration(milliseconds: 100)));
        await t.pump(const Duration(milliseconds: 150));
        t.takeException();
      }
      expect(find.byKey(const Key('open')), findsNothing, reason: 'the ${e.key} screen is on top');
      expect(find.byType(FloatingDock), findsNothing, reason: '${e.key}: no dock over it');
      await t.runAsync(() async {
        final b = shot.currentContext!.findRenderObject() as RenderRepaintBoundary;
        final img = await b.toImage(pixelRatio: 1);
        final d = await img.toByteData(format: ui.ImageByteFormat.png);
        File('/downloads/dockfix_${e.key}.png').writeAsBytesSync(d!.buffer.asUint8List());
      });
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 12));
      t.takeException();
    });
  }
}

Uint8List? _pngBytes;

class _Disk extends AssetLoader {
  const _Disk();
  @override
  Future<Map<String, dynamic>?> load(String path, Locale locale) async => Map<String, dynamic>.from(
      jsonDecode(await File('$path/${locale.languageCode}-${locale.countryCode}.json').readAsString()) as Map);
}
