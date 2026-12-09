import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:alsrori_app/common/themes.dart';
import 'package:alsrori_app/utilities/upload_activity.dart';
import 'package:alsrori_app/widgets/upload_progress_bar.dart';

/// The bar's brain, pinned: a job three files long, one done, the second on its way.
class _Running extends UploadActivityNotifier {
  @override
  UploadActivityState build() => const UploadActivityState(
        phase: UploadPhase.background,
        fraction: 0.42,
        total: 3,
        finished: 1,
        note: 'Continuing in the background',
      );
}

/// The same job, with the note the app passes in Arabic at hand-off.
class _RunningAr extends UploadActivityNotifier {
  @override
  UploadActivityState build() => const UploadActivityState(
        phase: UploadPhase.background,
        fraction: 0.42,
        total: 3,
        finished: 1,
        note: 'يستمر الرفع في الخلفية',
      );
}

class _Failed extends UploadActivityNotifier {
  @override
  UploadActivityState build() => const UploadActivityState(
        phase: UploadPhase.failed,
        fraction: 0.66,
        total: 3,
        finished: 2,
        failures: [
          UploadFailure(name: 'reel-final.mp4', reason: 'the site answered 500')
        ],
      );
}

/// A feed-shaped screen: the app bar, a post header, a photo block and the action row. It is a
/// stand-in for the feed so the bar can be judged against the kind of screen it sits on.
Widget _feedLike() => Scaffold(
      backgroundColor: const Color(0xFFF0F2F5),
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        title: const Text('alsrori',
            style: TextStyle(
                color: Color(0xFF1877F2),
                fontFamily: 'Poppins',
                fontSize: 24,
                fontWeight: FontWeight.w800)),
        actions: const [
          Icon(Icons.search, color: Color(0xFF606770)),
          SizedBox(width: 16),
          Icon(Icons.chat_bubble_outline, color: Color(0xFF606770)),
          SizedBox(width: 16),
        ],
      ),
      body: ListView(children: [
        Container(
          color: Colors.white,
          margin: const EdgeInsets.only(top: 8),
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          child: Row(children: [
            const CircleAvatar(radius: 20, backgroundColor: Color(0xFFB6C2CE)),
            const SizedBox(width: 10),
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: const [
              Text('Mahmoud Ali',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
              Text('3 h  ·  Public',
                  style: TextStyle(fontSize: 12, color: Color(0xFF65676B))),
            ]),
          ]),
        ),
        Container(
          color: Colors.white,
          child: Column(children: [
            Container(height: 220, color: const Color(0xFFB6C2CE)),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(children: const [
                Icon(Icons.thumb_up_alt_outlined, size: 18, color: Color(0xFF65676B)),
                SizedBox(width: 6),
                Text('React', style: TextStyle(fontSize: 13)),
                SizedBox(width: 18),
                Icon(Icons.mode_comment_outlined, size: 18, color: Color(0xFF65676B)),
                SizedBox(width: 6),
                Text('Comment', style: TextStyle(fontSize: 13)),
                SizedBox(width: 18),
                Icon(Icons.share_outlined, size: 18, color: Color(0xFF65676B)),
                SizedBox(width: 6),
                Text('Share', style: TextStyle(fontSize: 13)),
              ]),
            ),
          ]),
        ),
      ]),
    );

class _Disk extends AssetLoader {
  const _Disk();
  @override
  Future<Map<String, dynamic>?> load(String path, Locale locale) async =>
      Map<String, dynamic>.from(jsonDecode(await File(
              '$path/${locale.languageCode}-${locale.countryCode}.json')
          .readAsString()) as Map);
}

/// The app's own font, so the shot reads like the app and not like a test harness.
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
  });

  Future<void> pumpBar(WidgetTester t, GlobalKey shot,
      {required UploadActivityNotifier Function() activity}) async {
    final container = ProviderContainer(
        overrides: [uploadActivityProvider.overrideWith(activity)]);
    addTearDown(container.dispose);
    final nav = GlobalKey<NavigatorState>();
    await t.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: RepaintBoundary(
        key: shot,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          navigatorKey: nav,
          theme: appTheme(context: null),
          builder: (_, child) => UploadProgressHost(
              navigatorKey: nav, child: child ?? const SizedBox.shrink()),
          home: _feedLike(),
        ),
      ),
    ));
    for (var i = 0; i < 4; i++) {
      await t.pump(const Duration(milliseconds: 200));
    }
  }

  testWidgets('the bar rides over the feed while a post uploads', (t) async {
    t.view.physicalSize = const Size(780, 1688);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    final shot = GlobalKey();
    await pumpBar(t, shot, activity: _Running.new);
    expect(find.byKey(const Key('upload_bar')), findsOneWidget);
    expect(find.textContaining('Continuing in the background'), findsOneWidget);

    final boundary =
        shot.currentContext!.findRenderObject() as RenderRepaintBoundary;
    await t.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 1);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      final out = File('/downloads/upload_bar_feed.png');
      await out.parent.create(recursive: true);
      await out.writeAsBytes(bytes!.buffer.asUint8List());
      // ignore: avoid_print
      print('WROTE ${out.path} ${await out.length()} bytes '
          '${image.width}x${image.height}');
    });
  });

  testWidgets('a failed job keeps a row he can tap, and the sheet names the file and the reason',
      (t) async {
    t.view.physicalSize = const Size(780, 1688);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    final shot = GlobalKey();
    await pumpBar(t, shot, activity: _Failed.new);
    expect(find.byKey(const Key('upload_bar_failed')), findsOneWidget);
    expect(find.textContaining('Tap to see why'), findsOneWidget);
    final boundary =
        shot.currentContext!.findRenderObject() as RenderRepaintBoundary;
    await t.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 1);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      final out = File('/downloads/upload_bar_failed.png');
      await out.writeAsBytes(bytes!.buffer.asUint8List());
      // ignore: avoid_print
      print('WROTE ${out.path} ${await out.length()} bytes');
    });
    await t.tap(find.byKey(const Key('upload_bar_failed')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(find.textContaining('reel-final.mp4'), findsWidgets);
    expect(find.textContaining('the site answered 500'), findsWidgets);
  });

  testWidgets('a quiet app shows no bar at all', (t) async {
    t.view.physicalSize = const Size(780, 1688);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    final shot = GlobalKey();
    await pumpBar(t, shot, activity: UploadActivityNotifier.new);
    expect(find.byKey(const Key('upload_bar')), findsNothing);
    expect(find.byKey(const Key('upload_bar_failed')), findsNothing);
  });

  /// The app is Arabic first: the same two states, in Arabic, right to left, with the strings the
  /// app's own ar-SA file carries.
  Future<void> pumpArabic(WidgetTester t, GlobalKey shot,
      {required UploadActivityNotifier Function() activity}) async {
    final container = ProviderContainer(
        overrides: [uploadActivityProvider.overrideWith(activity)]);
    addTearDown(container.dispose);
    final nav = GlobalKey<NavigatorState>();
    await t.runAsync(() async {
      await t.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: RepaintBoundary(
          key: shot,
          child: EasyLocalization(
            supportedLocales: const [Locale('ar', 'SA'), Locale('en', 'US')],
            path: 'assets/translations',
            assetLoader: const _Disk(),
            fallbackLocale: const Locale('en', 'US'),
            startLocale: const Locale('ar', 'SA'),
            child: Builder(
              builder: (c) => MaterialApp(
                debugShowCheckedModeBanner: false,
                navigatorKey: nav,
                locale: c.locale,
                supportedLocales: c.supportedLocales,
                localizationsDelegates: c.localizationDelegates,
                theme: () {
                  final base = appTheme(context: null);
                  /* the app uses Tajawal for Arabic; Poppins has no Arabic glyphs */
                  return base.copyWith(
                      textTheme: base.textTheme.apply(fontFamily: 'Tajawal'));
                }(),
                builder: (_, child) => UploadProgressHost(
                    navigatorKey: nav, child: child ?? const SizedBox.shrink()),
                home: _feedLike(),
              ),
            ),
          ),
        ),
      ));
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
      final image = await boundary.toImage(pixelRatio: 1);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      final out = File(path);
      await out.writeAsBytes(bytes!.buffer.asUint8List());
      // ignore: avoid_print
      print('WROTE $path ${await out.length()} bytes');
    });
  }

  testWidgets('the bar in Arabic, right to left, with the app\'s own strings', (t) async {
    t.view.physicalSize = const Size(780, 1688);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    final shot = GlobalKey();
    await pumpArabic(t, shot, activity: _RunningAr.new);
    expect(find.text('يستمر الرفع في الخلفية'), findsOneWidget);
    await shoot(t, shot, '/downloads/upload_bar_feed_ar.png');
  });

  testWidgets('the failed row in Arabic, right to left, with the chevron flipped', (t) async {
    t.view.physicalSize = const Size(780, 1688);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    final shot = GlobalKey();
    await pumpArabic(t, shot, activity: _Failed.new);
    expect(find.text('لم يتم رفع ملف. اضغط لمعرفة السبب.'), findsOneWidget);
    expect(find.byIcon(Icons.chevron_left), findsOneWidget);
    expect(find.byIcon(Icons.chevron_right), findsNothing);
    await shoot(t, shot, '/downloads/upload_bar_failed_ar.png');
  });
}
