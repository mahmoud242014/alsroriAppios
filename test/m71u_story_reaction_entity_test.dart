import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:network_image_mock/network_image_mock.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/screens/feed/story_viewers_sheet.dart'
    show storyViewersFetcher, showStoryViewersSheet;
import 'package:alsrori_app/utilities/story_viewer_reaction.dart';

/* The site can hand a reaction over HTML-encoded (`&hearts;`, `&#10084;`). The viewers sheet draws
   the reaction as text, so an undecoded entity reaches the screen as those characters instead of
   the heart the site meant. These tests pin the decode at the edge. */
Map viewerWith({required String key, required String emoji}) => {
      'user_fullname': 'منى',
      'user_name': 'mona',
      'user_picture': 'https://example.com/mona.jpg',
      'has_reaction': 1,
      'reaction_key': key,
      'reaction_emoji': emoji,
    };

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    TestWidgetsFlutterBinding.ensureInitialized();
    await EasyLocalization.ensureInitialized();
    ByteData tj(List<int> b) => ByteData.sublistView(Uint8List.fromList(b));
    /* DejaVu carries U+2665, so the decoded heart draws as a heart in the captured screenshot;
       Tajawal stays the primary family so the Arabic labels are readable too */
    await (FontLoader('DejaVu')
          ..addFont(File('/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf').readAsBytes().then(tj)))
        .load();
    await (FontLoader('Tajawal')
          ..addFont(File('assets/fonts/Tajawal/Tajawal-Regular.ttf').readAsBytes().then(tj)))
        .load();
  });

  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => Directory.systemTemp.createTempSync().path,
    );
  });

  test('a named entity becomes the character it names', () {
    final r = storyViewerReaction(viewerWith(key: 'heart', emoji: '&hearts;'));
    expect(r.emoji, '\u2665', reason: '&hearts; is the HTML name for the heart');
    expect(r.emoji.contains('&'), isFalse);
  });

  test('a numeric entity becomes the character it names', () {
    expect(storyViewerReaction(viewerWith(key: '', emoji: '&#10084;')).emoji, '\u2764');
    expect(storyViewerReaction(viewerWith(key: '', emoji: '&#x2764;')).emoji, '\u2764');
  });

  test('a row with no reaction stays empty, and a plain emoji is untouched', () {
    expect(storyViewerReaction({'has_reaction': 0, 'reaction_key': 'love'}).isEmpty, isTrue);
    expect(storyViewerReaction(viewerWith(key: 'love', emoji: '\u2764')).emoji, '\u2764');
  });

  testWidgets('the viewers sheet draws the heart, not the entity', (t) async {
    final saved = storyViewersFetcher;
    storyViewersFetcher = (mediaId) async => {
          'statusCode': 200,
          'body': {
            'data': [
              viewerWith(key: 'heart', emoji: '&hearts;'),
            ]
          }
        };
    addTearDown(() => storyViewersFetcher = saved);
    t.view.physicalSize = const Size(900, 1200);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await mockNetworkImagesFor(() async {
      await t.pumpWidget(EasyLocalization(
        supportedLocales: const [Locale('ar', 'SA')],
        path: 'assets/translations',
        fallbackLocale: const Locale('ar', 'SA'),
        startLocale: const Locale('ar', 'SA'),
        child: RepaintBoundary(
          key: const Key('shot'),
          child: Builder(
          builder: (context) => MaterialApp(
            locale: context.locale,
            supportedLocales: context.supportedLocales,
            localizationsDelegates: context.localizationDelegates,
            theme: ThemeData(fontFamily: 'Tajawal', fontFamilyFallback: const ['DejaVu']),
            home: Scaffold(
              backgroundColor: Colors.black,
              body: Center(
                child: Builder(
                  builder: (inner) => TextButton(
                    key: const Key('open_viewers'),
                    onPressed: () => showStoryViewersSheet(inner, 5),
                    child: const Text('open'),
                  ),
                ),
              ),
            ),
          ),
        ),
        ),
      ));
      /* EasyLocalization loads its assets off the test's fake clock: let it settle, then pump */
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 300)));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      await t.tap(find.byKey(const Key('open_viewers')));
      await t.pumpAndSettle();

      expect(find.text('\u2665'), findsOneWidget,
          reason: 'the heart itself is drawn where the entity used to be');
      expect(find.textContaining('&hearts;'), findsNothing);

      /* a screenshot of the real sheet, so the fix is seen and not only asserted */
      final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(const Key('shot')));
      await t.runAsync(() async {
        final img = await boundary.toImage(pixelRatio: 2);
        final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
        const out = '/downloads/m71u_story_reaction_heart.png';
        if (bytes != null && Directory('/downloads').existsSync()) {
          File(out).writeAsBytesSync(bytes.buffer.asUint8List());
        }
      });
    });
  });
}
