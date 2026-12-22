import 'support/material_font.dart';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/widgets/ad_card.dart';
import 'package:alsrori_app/widgets/post_card.dart' show PostCard;
import 'package:alsrori_app/widgets/post_engagement.dart' show postStateReader;

/// The frame Main looks at: a sponsored card that promotes a real post, drawn as an ad - the
/// creative, the sponsored header, one wide call to action - with no reaction summary and no
/// Rate/Comment/Share row. Saves /downloads/ad_card_post_fixed.png.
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
    final mi = materialIconsFontPath();
    await (FontLoader('MaterialIcons')..addFont(File(mi).readAsBytes().then(tj))).load();
  });

  testWidgets('a sponsored post card keeps the post engagement and adds one wide CTA', (t) async {
    final saved = postStateReader;
    postStateReader = (id) async => {
          'post_id': 9001,
          'user_id': 7,
          'user_name': 'mahmoud',
          'user_fullname': 'متجر السروري',
          'text': 'خصم 30% على كل المنتجات هذا الأسبوع',
          'time': '2h',
          'reactions_total_count': 24,
          'comments': 6,
        };
    addTearDown(() => postStateReader = saved);
    PostCard.debugAvatarBuilder = (_) =>
        Container(width: 40, height: 40, color: const Color(0xFF9E9E9E));
    addTearDown(() => PostCard.debugAvatarBuilder = null);
    t.view.physicalSize = const Size(720, 1400);
    t.view.devicePixelRatio = 2.0;
    addTearDown(t.view.reset);

      await t.pumpWidget(EasyLocalization(
        supportedLocales: const [Locale('ar', 'SA')],
        path: 'assets/translations',
        fallbackLocale: const Locale('ar', 'SA'),
        startLocale: const Locale('ar', 'SA'),
        child: Builder(
          builder: (context) => MaterialApp(
            locale: context.locale,
            supportedLocales: context.supportedLocales,
            localizationsDelegates: context.localizationDelegates,
            theme: ThemeData(
                fontFamily: 'Tajawal',
                useMaterial3: true,
                scaffoldBackgroundColor: const Color(0xFFF0F2F5)),
            debugShowCheckedModeBanner: false,
            home: RepaintBoundary(
              key: const ValueKey('frame'),
              child: Scaffold(
                body: AdCard(
                    ad: const {
                      'advertiser_name': 'متجر السروري',
                      'title': 'خصم على كل المنتجات هذا الأسبوع',
                      'post_id': 9001,
                      'url': 'https://alsrori.com/offer',
                    },
                    imageBuilder: (_) => Container(color: const Color(0xFF6A1B3D)),
                  ),
              ),
            ),
          ),
        ),
      ));
      for (var i = 0; i < 30 && find.byKey(const Key('ad_post')).evaluate().isEmpty; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await t.pump(const Duration(milliseconds: 50));
      }
      expect(find.byKey(const Key('ad_post')), findsOneWidget);
      /* the post's own engagement is there; only the ad's message box is gone */
      expect(find.byKey(const Key('post_actions')), findsOneWidget);
      expect(find.byKey(const Key('ad_message')), findsNothing);
      expect(find.byKey(const Key('ad_cta')), findsOneWidget);

      final boundary =
          t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('frame')));
      await t.runAsync(() async {
        final image = await boundary.toImage(pixelRatio: 2.0);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        await File('/downloads/ad_card_post_fixed.png')
            .writeAsBytes(bytes!.buffer.asUint8List());
      });
  });
}
