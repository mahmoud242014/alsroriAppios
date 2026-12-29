import 'support/material_font.dart';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/common/themes.dart' show appTheme;
import 'package:alsrori_app/screens/feed/ad_campaign_screens.dart';
import 'package:alsrori_app/screens/feed/money_gifts.dart' show moneyStatusFetcher;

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

/// The create form as a phone draws it, saved under /downloads so the fields can be looked at
/// instead of assumed: the client said targeting and placement were not among the choices.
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

  setUp(() {
    setWalletCaps({'ads_write': true, 'transfer': true, 'convert': true});
    moneyStatusFetcher = (path) async => {
          'statusCode': 200,
          'body': {
            'data': {'ads_app_enabled': 1, 'transfers_app_enabled': 1}
          }
        };
  });

  testWidgets('the create form, top and bottom, at phone size', (t) async {
    debugDisableShadows = false;
    t.view.physicalSize = const Size(720, 1600);
    t.view.devicePixelRatio = 2.0;
    addTearDown(t.view.reset);
    await t.pumpWidget(EasyLocalization(
      supportedLocales: const [Locale('ar', 'SA')],
      path: 'assets/translations',
      assetLoader: const _DiskAssetLoader(),
      fallbackLocale: const Locale('ar', 'SA'),
      startLocale: const Locale('ar', 'SA'),
      child: Builder(
        builder: (context) => MaterialApp(
          locale: context.locale,
          supportedLocales: context.supportedLocales,
          localizationsDelegates: context.localizationDelegates,
          theme: appTheme(isDark: false, context: context),
          debugShowCheckedModeBanner: false,
          home: const RepaintBoundary(
              key: ValueKey('frame'),
              child: CampaignFormScreen()),
        ),
      ),
    ));
    for (var i = 0; i < 25; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await t.pump(const Duration(milliseconds: 50));
    }
    Future<void> shoot(String file) async {
      final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('frame')));
      await t.runAsync(() async {
        final image = await boundary.toImage(pixelRatio: 2.0);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        await File('/downloads/$file').writeAsBytes(bytes!.buffer.asUint8List());
      });
    }

    await shoot('ad_form_top.png');
    /* the targeting block is below the fold: scroll it into the frame and shoot it too */
    await t.scrollUntilVisible(find.byKey(const ValueKey('ad-allow-messages')), 220,
        scrollable: find.byType(Scrollable).first);
    await t.pump(const Duration(milliseconds: 300));
    await shoot('ad_form_targeting.png');
    debugDisableShadows = true;
  });
}
