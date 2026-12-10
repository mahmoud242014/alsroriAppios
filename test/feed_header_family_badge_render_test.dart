import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show FontLoader, MethodChannel;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:network_image_mock/network_image_mock.dart';
import 'package:timeago_flutter/timeago_flutter.dart' as timeago;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/common/themes.dart';
import 'package:alsrori_app/utilities/timeago_locale/languages/ar.dart';
import 'package:alsrori_app/widgets/family_badge.dart';
import 'package:alsrori_app/widgets/post_card.dart';

/// The feed header as the user sees it: his own post, verified, family badge on. One card, 412
/// logical pixels wide, in the app's light and dark themes, Arabic first and right to left.
Map<String, dynamic> _post() => {
      'post_id': '77',
      'post_type': 'text',
      'privacy': 'public',
      'time': DateTime.now()
          .toUtc()
          .subtract(const Duration(hours: 3))
          .toString()
          .split('.')
          .first,
      'text_plain': 'منشور من عائلة السروري',
      'post_author_id': '12',
      'post_author_name': 'محمود علي',
      'post_author_picture': 'https://example.com/avatar.jpg',
      'post_author_verified': '1',
      'post_author_family_verified': 1,
      'reactions_total_count': 3,
      'comments': '0',
      'shares': '0',
      'photos': const [],
    };

class _Disk extends AssetLoader {
  const _Disk();
  @override
  Future<Map<String, dynamic>?> load(String path, Locale locale) async =>
      Map<String, dynamic>.from(jsonDecode(await File(
              '$path/${locale.languageCode}-${locale.countryCode}.json')
          .readAsString()) as Map);
}

Future<void> _loadFonts() async {
  final home = Platform.environment['HOME'] ?? '';
  for (final entry in {
    'Poppins': [
      'assets/fonts/Poppins/Poppins-Regular.ttf',
      'assets/fonts/Poppins/Poppins-Bold.ttf',
    ],
    'Tajawal': [
      'assets/fonts/Tajawal/Tajawal-Regular.ttf',
      'assets/fonts/Tajawal/Tajawal-Bold.ttf',
    ],
    'MaterialIcons': [
      '$home/alsrori/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    ],
  }.entries) {
    final loader = FontLoader(entry.key);
    for (final path in entry.value) {
      loader.addFont(File(path).readAsBytes().then(
          (b) => ByteData.view(Uint8List.fromList(b).buffer)));
    }
    await loader.load();
  }
}

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    TestWidgetsFlutterBinding.ensureInitialized();
    await _loadFonts();
    timeago.setLocaleMessages('ar', ArabicTimeagoMessages());
  });

  setUp(() {
    /* the avatar goes through the image cache, which asks the platform for a temp directory */
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => Directory.systemTemp.createTempSync().path,
    );
  });

  Future<void> pumpHeader(WidgetTester t, GlobalKey shot,
      {required bool dark}) async {
    await t.runAsync(() async {
      await t.pumpWidget(RepaintBoundary(
        key: shot,
        child: EasyLocalization(
          supportedLocales: const [Locale('ar', 'SA'), Locale('en', 'US')],
          path: 'assets/translations',
          assetLoader: const _Disk(),
          fallbackLocale: const Locale('en', 'US'),
          startLocale: const Locale('ar', 'SA'),
          child: Builder(
            builder: (c) => ProviderScope(
              child: MaterialApp(
                debugShowCheckedModeBanner: false,
                locale: c.locale,
                supportedLocales: c.supportedLocales,
                localizationsDelegates: c.localizationDelegates,
                theme: () {
                  final base = appTheme(isDark: dark, context: null);
                  /* Arabic first: Tajawal, because Poppins carries no Arabic glyphs */
                  return base.copyWith(
                      textTheme: base.textTheme.apply(fontFamily: 'Tajawal'));
                }(),
                home: Scaffold(
                  backgroundColor:
                      dark ? const Color(0xFF18191A) : const Color(0xFFF0F2F5),
                  body: ListView(
                    padding: const EdgeInsets.symmetric(horizontal: 0),
                    children: [PostCard(post: _post())],
                  ),
                ),
              ),
            ),
          ),
        ),
      ));
      /* the badge is an asset image, decoded off the paint path: let it land before the shot */
      final context = shot.currentContext!;
      await precacheImage(const AssetImage(FamilyBadge.asset), context);
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    for (var i = 0; i < 4; i++) {
      await t.pump(const Duration(milliseconds: 200));
    }
  }

  Future<void> shoot(WidgetTester t, GlobalKey shot, String path) async {
    final boundary =
        shot.currentContext!.findRenderObject() as RenderRepaintBoundary;
    await t.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      final out = File(path);
      await out.parent.create(recursive: true);
      await out.writeAsBytes(bytes!.buffer.asUint8List());
      // ignore: avoid_print
      print('WROTE $path ${await out.length()} bytes ${image.width}x${image.height}');
    });
  }

  testWidgets('the A on the reel player, at the site\'s 16 px', (t) async {
    t.view.physicalSize = const Size(824, 400);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    final shot = GlobalKey();
    await t.runAsync(() async {
      await t.pumpWidget(RepaintBoundary(
        key: shot,
        child: Directionality(
          textDirection: ui.TextDirection.rtl,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: () {
              final base = appTheme(isDark: true, context: null);
              return base.copyWith(
                  textTheme: base.textTheme.apply(fontFamily: 'Tajawal'));
            }(),
            home: Scaffold(
              backgroundColor: Colors.black,
              body: Align(
                alignment: Alignment.bottomRight,
                child: Container(
                  decoration: const BoxDecoration(
                      gradient: LinearGradient(
                          begin: Alignment.bottomCenter,
                          end: Alignment.topCenter,
                          colors: [Colors.black87, Colors.transparent])),
                  padding: const EdgeInsets.fromLTRB(12, 20, 12, 14),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    const CircleAvatar(
                        radius: 16, backgroundColor: Color(0xFF3A3A3A)),
                    const SizedBox(width: 8),
                    const Flexible(
                      child: AuthorLine(
                        name: 'محمود علي',
                        verified: true,
                        family: true,
                        style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                            fontSize: 15),
                        badgeSize: 16,
                        tickSize: 15,
                      ),
                    ),
                    const SizedBox(width: 6),
                    const Text('قبل 3 ساعات',
                        style:
                            TextStyle(color: Colors.white70, fontSize: 12)),
                  ]),
                ),
              ),
            ),
          ),
        ),
      ));
      await precacheImage(const AssetImage(FamilyBadge.asset), shot.currentContext!);
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    for (var i = 0; i < 4; i++) {
      await t.pump(const Duration(milliseconds: 200));
    }
    final badgeRect = t.getRect(find.byType(FamilyBadge));
    expect(badgeRect.width, closeTo(16, 0.5));
    await shoot(t, shot, '/downloads/reel_player_badge.png');
  });

  for (final dark in [false, true]) {
    testWidgets('the A badge in the feed header, ${dark ? 'dark' : 'light'}',
        (t) async {
      /* 412 logical pixels wide, the width the user's phone reports */
      t.view.physicalSize = const Size(824, 1000);
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      final shot = GlobalKey();
      await mockNetworkImagesFor(() => pumpHeader(t, shot, dark: dark));

      expect(find.byType(FamilyBadge), findsOneWidget);
      expect(find.byIcon(Icons.verified), findsOneWidget);

      /* The site's order, in Arabic: the A first (rightmost), then the name, then the check.
         All three sit on the same line. */
      final nameRect = t.getRect(find.text('محمود علي'));
      final badgeRect = t.getRect(find.byType(FamilyBadge));
      final tickRect = t.getRect(find.byIcon(Icons.verified));
      // ignore: avoid_print
      print('GEOM name=$nameRect badge=$badgeRect tick=$tickRect');
      expect((badgeRect.center.dy - nameRect.center.dy).abs(), lessThan(4));
      expect((tickRect.center.dy - nameRect.center.dy).abs(), lessThan(4));
      expect(badgeRect.left, greaterThanOrEqualTo(nameRect.right - 1),
          reason: 'the A comes before the name');
      expect(tickRect.right, lessThanOrEqualTo(nameRect.left + 1),
          reason: 'the check comes after the name');
      /* the gap sits on the side the language starts from, so it never touches the name */
      expect(badgeRect.left - nameRect.right, greaterThanOrEqualTo(3));
      expect(badgeRect.width, closeTo(18, 0.5), reason: 'the site draws the A at 18 px');

      await shoot(t, shot,
          '/downloads/feed_header_badge_${dark ? 'dark' : 'light'}.png');
    });
  }
}
