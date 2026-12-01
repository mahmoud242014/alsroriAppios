import 'dart:io';
import 'dart:ui' as ui;
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:alsrori_app/widgets/reaction_art.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:alsrori_app/providers/system_provider.dart';
import 'package:alsrori_app/screens/feed/feed_screen.dart';
import 'package:alsrori_app/screens/feed/reactors_sheet.dart';

/// Readable renders (real Tajawal + Material icon fonts, real shadows, local sample photos).
/// Run: flutter test test/strip_viewer_render_test.dart --update-goldens   (then inspect the PNGs)
Future<void> _loadFonts() async {
  final root =
      '${Platform.environment['HOME']}/alsrori/flutter335/bin/cache/artifacts/material_fonts';
  Future<ByteData> bd(String f) async =>
      ByteData.sublistView(await File('$root/$f').readAsBytes());
  await (FontLoader('Roboto')
        ..addFont(bd('Roboto-Regular.ttf'))
        ..addFont(bd('Roboto-Medium.ttf'))
        ..addFont(bd('Roboto-Bold.ttf')))
      .load();
  await (FontLoader('MaterialIcons')..addFont(bd('MaterialIcons-Regular.otf')))
      .load();
  final f = FontLoader('Tajawal');
  for (final e in Directory('assets/fonts')
      .listSync(recursive: true)
      .whereType<File>()
      .where((e) => e.path.contains('Tajawal') && e.path.endsWith('.ttf'))) {
    f.addFont(Future.value(ByteData.sublistView(e.readAsBytesSync())));
  }
  await f.load();
}

Map<String, dynamic> post() => {
      'post_id': '9',
      'post_type': 'photos',
      'privacy': 'public',
      'time': DateTime.now()
          .toUtc()
          .subtract(const Duration(hours: 3))
          .toString()
          .split('.')
          .first,
      'text_plain': 'صورة من رحلة أمس إلى الإسكندرية',
      'post_author_name': 'سارة أحمد',
      'post_author_picture': '',
      'reactions_total_count': 12,
      'reaction_love_count': 7,
      'reaction_like_count': 4,
      'reaction_haha_count': 1,
      'comments': '5',
      'shares': '2',
      'i_react': false,
      'photos': [
        {'source': 'photos/a.jpg'},
        {'source': 'photos/b.jpg'}
      ],
    };

final _p0 = MemoryImage(File('test/fixtures/photo0.jpg').readAsBytesSync());
final _p1 = MemoryImage(File('test/fixtures/photo1.jpg').readAsBytesSync());

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    TestWidgetsFlutterBinding.ensureInitialized();
    await EasyLocalization.ensureInitialized();
    await _loadFonts();
  });
  setUp(() {
    debugDisableShadows = false;
    final prev = FlutterError.onError;
    FlutterError.onError = (d) {
      if (!d.exceptionAsString().contains('statusCode') && !d.exceptionAsString().contains('HttpException')) prev?.call(d);
    };
    addTearDown(() => FlutterError.onError = prev);
    PostCard.reactRequest = (id, r) async => 200;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => Directory.systemTemp.createTempSync().path,
    );
  });
  tearDown(() => debugDisableShadows = true);

  Map<String, dynamic> who(int id, String name, String r) => {
        'user_id': id, 'user_name': 'u$id', 'user_fullname': name, 'user_picture': 'av/$id.jpg', 'reaction': r,
      };

  testWidgets('post card and photo viewer open the reactors sheet; readable Arabic 320 px, light and dark', (t) async {
    final asked = <Map>[];
    final prevErr = FlutterError.onError;
    FlutterError.onError = (d) {
      final m = d.exceptionAsString();
      if (!m.contains('statusCode') && !m.contains('HttpException')) prevErr?.call(d);
    };
    addTearDown(() => FlutterError.onError = prevErr);
    debugReactorAvatar = (u) => u.contains('1') || u.contains('3') ? _p0 : _p1;
    debugReactorsApi = (e, q) async {
      asked.add({...q});
      final all = [
        who(1, 'جمعة عبدالستار ابوخميس', 'like'),
        who(2, 'ام عبدالله', 'love'),
        who(3, 'Ahmed Gomaa Shehata', 'haha'),
        who(4, 'سنا ابراهيم', 'like'),
        who(5, 'يوسف ابوحجر', 'love'),
      ];
      final rows = q['type'] == 'all' ? all : all.where((r) => r['reaction'] == q['type']).toList();
      return {'statusCode': 200, 'body': {'data': rows, 'has_more': false}};
    };
    addTearDown(() {
      debugReactorsApi = null;
      debugReactorAvatar = null;
    });
    t.view.devicePixelRatio = 3;
    t.view.physicalSize = const Size(320 * 3.0, 700 * 3.0);
    addTearDown(t.view.reset);
    final dark = ValueNotifier(false);
    final shot = GlobalKey();
    await t.pumpWidget(EasyLocalization(
      supportedLocales: const [Locale('ar', 'SA')],
      path: 'assets/translations',
      fallbackLocale: const Locale('ar', 'SA'),
      startLocale: const Locale('ar', 'SA'),
      child: Builder(
        builder: (context) => ProviderScope(
          overrides: [systemProvider.overrideWith((ref) => {'system_uploads': 'u'})],
          child: ValueListenableBuilder<bool>(
            valueListenable: dark,
            builder: (context, d, _) => MaterialApp(
              locale: context.locale,
              supportedLocales: context.supportedLocales,
              localizationsDelegates: context.localizationDelegates,
              debugShowCheckedModeBanner: false,
              theme: ThemeData(
                fontFamily: 'Tajawal',
                useMaterial3: true,
                brightness: d ? Brightness.dark : Brightness.light,
                scaffoldBackgroundColor: d ? const Color(0xFF18191A) : const Color(0xFFF0F2F5),
              ),
              builder: (c, ch) => RepaintBoundary(key: shot, child: ch!),
              home: Scaffold(
                body: ListView(children: [
                  PostCard(
                    post: post(),
                    photoBuilder: (u) => Image(image: u.contains('a.jpg') ? _p0 : _p1, fit: BoxFit.cover, gaplessPlayback: true),
                    galleryProvider: (u) => u.contains('a.jpg') ? _p0 : _p1,
                  ),
                ]),
              ),
            ),
          ),
        ),
      ),
    ));
    // translations load over real async file I/O; give it real time before pumping
    await t.runAsync(() => Future.delayed(const Duration(milliseconds: 800)));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    final ctx = t.element(find.byType(PostCard));
    await t.runAsync(() async {
      for (final m in [_p0, _p1]) {
        await precacheImage(m, ctx).timeout(const Duration(seconds: 5), onTimeout: () {});
      }
      for (final r in ['like', 'love', 'haha', 'wow', 'sad', 'angry', 'yay']) {
        await precacheImage(MemoryImage(reactionPngBytes(r)!), ctx).timeout(const Duration(seconds: 5), onTimeout: () {});
      }
      await Future.delayed(const Duration(milliseconds: 300));
    });
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    Future<void> save(String n) async {
      final bytes = await t.runAsync(() async {
        final b = shot.currentContext!.findRenderObject() as RenderRepaintBoundary;
        return (await (await b.toImage(pixelRatio: 1.5)).toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
      });
      File('/downloads/reactors_$n.png').writeAsBytesSync(bytes!);
    }

    for (final d in [false, true]) {
      final n = d ? 'dark' : 'light';
      dark.value = d;
      await t.pump(const Duration(milliseconds: 400));
      /* from the post card count row */
      asked.clear();
      await t.tap(find.byKey(const Key('post_reactors_open')));
      await t.pump(const Duration(milliseconds: 400));
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 300)));
      await t.pump(const Duration(milliseconds: 400));
      expect(find.byKey(const Key('reactors_sheet')), findsOneWidget);
      expect(asked.first['type'], 'all');
      expect(find.byKey(const Key('reactors_tab_love')), findsOneWidget);
      expect(find.byKey(const Key('reactors_tab_angry')), findsNothing);
      await save('card_all_$n');
      await t.tap(find.byKey(const Key('reactors_tab_love')));
      await t.pump(const Duration(milliseconds: 300));
      await t.pump(const Duration(milliseconds: 300));
      expect(asked.last['type'], 'love');
      expect(find.byKey(const Key('reactor_2')), findsOneWidget);
      expect(find.byKey(const Key('reactor_1')), findsNothing);
      await save('card_love_$n');
      Navigator.of(t.element(find.byKey(const Key('reactors_sheet')))).pop();
      await t.pump(const Duration(seconds: 1));
      await t.pump(const Duration(seconds: 1));
      expect(find.byKey(const Key('reactors_sheet')), findsNothing);
      /* from the photo viewer footer */
      await t.tap(find.byKey(const Key('photo_tile_0')));
      await t.pump(const Duration(milliseconds: 500));
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 600)));
      await t.pump(const Duration(milliseconds: 500));
      asked.clear();
      await t.tap(find.byKey(const Key('viewer_reactors_open')));
      await t.pump(const Duration(milliseconds: 400));
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 300)));
      await t.pump(const Duration(milliseconds: 400));
      expect(find.byKey(const Key('reactors_sheet')), findsOneWidget);
      expect(asked.first['type'], 'all');
      await save('viewer_$n');
      Navigator.of(t.element(find.byKey(const Key('reactors_sheet')))).pop();
      await t.pump(const Duration(milliseconds: 500));
      await t.tap(find.byKey(const Key('gallery_close')));
      await t.pump(const Duration(milliseconds: 600));
    }
    await t.pumpAndSettle(const Duration(seconds: 6));
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 30));
    debugDisableShadows = true;
  });
}
