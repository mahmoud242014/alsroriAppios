import 'support/material_font.dart';
import 'support/exception_drain.dart';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/rendering.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:network_image_mock/network_image_mock.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:alsrori_app/utilities/timeago_locale/timeago_locale.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:alsrori_app/screens/feed/feed_screen.dart';

Future<void> _loadFonts() async {
  final root = materialFontsDir();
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

final Map<String, MemoryImage> _imgs = {};
Widget _photo(String url) => Image(image: _imgs[url]!, fit: BoxFit.cover, width: double.infinity, height: double.infinity);

Map post(String id, String text, int photos) => {
      'post_id': id,
      'post_type': photos > 0 ? 'photos' : 'text',
      'privacy': 'public',
      'time': DateTime.now().toUtc().subtract(const Duration(hours: 3)).toString().split('.').first,
      'text_plain': text,
      'post_author_name': 'Mahmoud Ali',
      'post_author_picture': 'https://example.com/a.jpg',
      'post_author_verified': '1',
      'reactions_total_count': 12,
      'comments': '4',
      'shares': '1',
      'photos': [for (var i = 0; i < photos; i++) {'source': 'p/$i'}],
    };

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    TestWidgetsFlutterBinding.ensureInitialized();
    await EasyLocalization.ensureInitialized();
    setLocaleMessagesForLocale('ar'); // same as main()
    await _loadFonts();
  });
  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => Directory.systemTemp.createTempSync().path,
    );
  });

  testWidgets('the post card at 320 px', (tester) async {
    final onePixel = MemoryImage(base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg=='));
    for (var i = 0; i < 7; i++) {
      _imgs['p/$i'] = onePixel;
    }
    tester.view.physicalSize = const Size(320 * 3, 1900);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final p1 = post('1', 'أهلاً بالجميع في السروري، ده نص طويل شوية عشان نشوف السطر على 320', 0)
      ..['comments'] = '12'
      ..['shares'] = '3';
    await mockNetworkImagesFor(() async {
      await tester.pumpWidget(EasyLocalization(
        supportedLocales: const [Locale('ar', 'SA')],
        path: 'assets/translations',
        fallbackLocale: const Locale('ar', 'SA'),
        startLocale: const Locale('ar', 'SA'),
        child: Builder(builder: (context) => ProviderScope(
          child: MaterialApp(
            locale: context.locale,
            supportedLocales: context.supportedLocales,
            localizationsDelegates: context.localizationDelegates,
            theme: ThemeData(fontFamily: 'Tajawal', useMaterial3: true, scaffoldBackgroundColor: const Color(0xFFF0F2F5)),
            home: RepaintBoundary(
              key: const ValueKey('bar_frame'),
              child: Scaffold(
                body: ListView(children: [
                  const PostComposerBar(),
                  PostCard(post: p1, photoBuilder: _photo),
                ]),
              ),
            ),
          ),
        )),
      ));
      await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 300)));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.runAsync(() async {
        for (final i in _imgs.values) {
          await precacheImage(i, tester.element(find.byType(Scaffold)));
        }
      });
      final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('bar_frame')));
      await tester.runAsync(() async {
        final image = await boundary.toImage(pixelRatio: 2.0);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        await File('/downloads/post_card_320.png').writeAsBytes(bytes!.buffer.asUint8List());
      });
      drainExceptions(tester);
    });
  });

  testWidgets('the post card action bar, as the feed draws it', (tester) async {
    /* a flat stand-in picture: this frame is about the action bar, and the repo carries no photo
       fixtures in this worktree */
    final onePixel = MemoryImage(base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg=='));
    for (var i = 0; i < 7; i++) {
      _imgs['p/$i'] = onePixel;
    }
    tester.view.physicalSize = const Size(1080, 2220);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final p1 = post('1', 'أهلاً بالجميع في السروري', 0)..['comments'] = '12'..['shares'] = '3';
    final p2 = post('2', 'رحلة الأمس، صور من المعرض والسوق القديم مع الأصدقاء في وسط البلد', 3);
    await mockNetworkImagesFor(() async {
      await tester.pumpWidget(EasyLocalization(
        supportedLocales: const [Locale('ar', 'SA')],
        path: 'assets/translations',
        fallbackLocale: const Locale('ar', 'SA'),
        startLocale: const Locale('ar', 'SA'),
        child: Builder(builder: (context) => ProviderScope(
          child: MaterialApp(
            locale: context.locale,
            supportedLocales: context.supportedLocales,
            localizationsDelegates: context.localizationDelegates,
            theme: ThemeData(fontFamily: 'Tajawal', useMaterial3: true, scaffoldBackgroundColor: const Color(0xFFF0F2F5)),
            home: RepaintBoundary(
              key: const ValueKey('bar_frame'),
              child: Scaffold(
                body: ListView(children: [
                  const PostComposerBar(),
                  PostCard(post: p1, photoBuilder: _photo),
                  PostCard(post: p2, photoBuilder: _photo),
                ]),
              ),
            ),
          ),
        )),
      ));
      // translations load over real async file I/O; give it real time before settling
      await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 300)));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.runAsync(() async {
        for (final i in _imgs.values) {
          await precacheImage(i, tester.element(find.byType(Scaffold)));
        }
      });
      final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('bar_frame')));
      await tester.runAsync(() async {
        final image = await boundary.toImage(pixelRatio: 3.0);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        await File('/downloads/post_card_bar.png').writeAsBytes(bytes!.buffer.asUint8List());
      });
      drainExceptions(tester);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 10));
      drainExceptions(tester);
    });
  });
}
