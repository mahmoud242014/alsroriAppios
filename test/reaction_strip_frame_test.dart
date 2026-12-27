import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/common/themes.dart' show appTheme;
import 'package:alsrori_app/screens/feed/reactors_sheet.dart';
import 'package:alsrori_app/widgets/reaction_strip.dart';
import 'package:alsrori_app/widgets/site_reaction_art.dart';

import 'support/app_fonts.dart';
import 'support/material_font.dart';

/// The reaction strip as a phone draws it: opened by holding a react button that sits at the
/// bottom of a post, the way the feed shows it.
class _Disk extends AssetLoader {
  const _Disk();
  @override
  Future<Map<String, dynamic>?> load(String path, Locale locale) async {
    final code = (locale.countryCode == null || locale.countryCode!.isEmpty)
        ? locale.languageCode
        : '${locale.languageCode}-${locale.countryCode}';
    final raw = await File('$path/$code.json').readAsString();
    return Map<String, dynamic>.from(jsonDecode(raw) as Map);
  }
}

class _Harness extends StatefulWidget {
  const _Harness();
  @override
  State<_Harness> createState() => _HarnessState();
}

class _HarnessState extends State<_Harness> {
  final _strip = ReactionStripController();

  @override
  void dispose() {
    _strip.dismiss();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Column(children: [
        Expanded(child: Container(color: const Color(0xFF6E7B8B))),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          child: Row(children: [
            Builder(builder: (bctx) {
              Rect anchor() {
                final box = bctx.findRenderObject() as RenderBox;
                return box.localToGlobal(Offset.zero) & box.size;
              }

              return GestureDetector(
                key: const Key('post_react_button'),
                onLongPressStart: (_) => _strip.show(
                  bctx,
                  anchor: anchor(),
                  types: siteReactionTypes,
                  selected: null,
                  look: (t) => (icon: Icons.circle, color: Colors.blue, label: t),
                  onPick: (_) {},
                ),
                child: TextButton.icon(
                  onPressed: () {},
                  icon: const Icon(Icons.sentiment_satisfied_alt_outlined, size: 20),
                  label: const Text('تفاعل'),
                ),
              );
            }),
            const Spacer(),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 10),
              child: Text('مشاركة'),
            ),
          ]),
        ),
      ]),
    );
  }
}

void main() {
  setUpAll(() async {
    await loadAppFonts();
    await loadIconFont();
    SharedPreferences.setMockInitialValues({'x-lang': 'ar'});
    await EasyLocalization.ensureInitialized();
  });

  testWidgets('the strip over its own button', (t) async {
    debugDisableShadows = false;
    t.view.physicalSize = const Size(780, 1688);
    t.view.devicePixelRatio = 2.0;
    addTearDown(t.view.reset);
    await t.pumpWidget(RepaintBoundary(
      key: const ValueKey('frame'),
      child: EasyLocalization(
      supportedLocales: const [Locale('ar', 'SA')],
      path: 'assets/translations',
      assetLoader: const _Disk(),
      fallbackLocale: const Locale('ar', 'SA'),
      startLocale: const Locale('ar', 'SA'),
      child: Builder(builder: (context) => MaterialApp(
        locale: context.locale,
        supportedLocales: context.supportedLocales,
        localizationsDelegates: context.localizationDelegates,
        theme: appTheme(isDark: true, context: context),
        debugShowCheckedModeBanner: false,
        home: const _Harness(),
      )),
    )));
    for (var i = 0; i < 8; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await t.pump(const Duration(milliseconds: 40));
    }
    await t.longPress(find.byKey(const Key('post_react_button')));
    await t.pump(const Duration(milliseconds: 250));
    await t.pump(const Duration(seconds: 1));
    expect(find.byKey(const Key('reaction_strip')), findsOneWidget);
    expect(find.byKey(const Key('reaction_item_like')), findsOneWidget, reason: 'one strip, not two');
    /* the faces are pictures now, and a picture decodes on real time: give them the frames to
       arrive, or the capture is a strip with an empty pill in it */
    for (var i = 0; i < 12; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
      await t.pump(const Duration(milliseconds: 40));
    }
    await t.pumpAndSettle(const Duration(milliseconds: 50));
    final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('frame')));
    await t.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2.0);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await File('/downloads/reaction_strip_check.png').writeAsBytes(bytes!.buffer.asUint8List());
    });
    debugDisableShadows = true;
  });

  testWidgets('the reactors sheet with four people', (t) async {
    debugDisableShadows = false;
    t.view.physicalSize = const Size(780, 1688);
    t.view.devicePixelRatio = 2.0;
    addTearDown(t.view.reset);
    debugReactorsApi = (e, q) async => {
          'statusCode': 200,
          'body': {
            'data': [
              {'user_id': 1, 'user_fullname': 'Mahmoud Ali', 'reaction': 'like', 'user_picture': '', 'user_verified': 1},
              {'user_id': 2, 'user_fullname': 'Kemo Kemo', 'reaction': 'love', 'user_picture': ''},
              {'user_id': 3, 'user_fullname': 'Mahmoud Aliali', 'reaction': 'love', 'user_picture': ''},
              {'user_id': 4, 'user_fullname': 'Sara Ahmed', 'reaction': 'like', 'user_picture': ''},
            ],
            'has_more': false,
          }
        };
    addTearDown(() => debugReactorsApi = null);
    await t.pumpWidget(EasyLocalization(
      supportedLocales: const [Locale('ar', 'SA')],
      path: 'assets/translations',
      assetLoader: const _Disk(),
      fallbackLocale: const Locale('ar', 'SA'),
      startLocale: const Locale('ar', 'SA'),
      child: Builder(builder: (context) => MaterialApp(
        locale: context.locale,
        supportedLocales: context.supportedLocales,
        localizationsDelegates: context.localizationDelegates,
        theme: appTheme(isDark: true, context: context),
        debugShowCheckedModeBanner: false,
        home: RepaintBoundary(
          key: const ValueKey('frame2'),
          child: Scaffold(
            backgroundColor: const Color(0xFF6E7B8B),
            body: Align(
              alignment: Alignment.bottomCenter,
              child: ReactorsSheet(postId: '9', counts: const {'like': 2, 'love': 2}),
            ),
          ),
        ),
      )),
    ));
    for (var i = 0; i < 12; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await t.pump(const Duration(milliseconds: 40));
    }
    final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('frame2')));
    await t.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2.0);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await File('/downloads/reactors_sheet_frame.png').writeAsBytes(bytes!.buffer.asUint8List());
    });
    debugDisableShadows = true;
  });
}
