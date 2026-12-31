import 'support/material_font.dart';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/screens/ads/ads_campaigns_screen.dart';
import 'package:alsrori_app/screens/ads/ads_dashboard_screen.dart';
import 'package:alsrori_app/screens/ads/ads_wallet_screen.dart';
import 'package:alsrori_app/common/themes.dart' show appTheme;
import 'package:alsrori_app/utilities/ads_api.dart';

/// The ads screens in both themes, from the site's own saved answers. Each screen is drawn twice,
/// light and dark, and saved under /downloads so the two frames can be compared side by side: the
/// question is whether a card, banner or button keeps a fixed colour of its own instead of
/// following the theme.
Map<String, dynamic> _fixture(String name) =>
    Map<String, dynamic>.from(jsonDecode(File('test/fixtures/$name').readAsStringSync()) as Map);

Map<String, dynamic> _data(String name) => adsData({'statusCode': 200, 'body': _fixture(name)});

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

Future<void> _shoot(WidgetTester t, Widget screen, String file, Brightness brightness) async {
  /* Widget tests turn shadows into hard black shapes by default, which drew a black ring around
     the floating button that the app never shows. Real shadows here, so the frame is what a
     phone shows; restored before the framework's end-of-test check. */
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
        /* the app's own theme, not a stand-in: the frame has to be the theme the phone draws */
        theme: appTheme(isDark: brightness == Brightness.dark, context: context),
        debugShowCheckedModeBanner: false,
        /* the campaign screen reads the identity provider for its acting-page line */
        home: RepaintBoundary(key: const ValueKey('frame'), child: ProviderScope(child: screen)),
      ),
    ),
  ));
  for (var i = 0; i < 25; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await t.pump(const Duration(milliseconds: 50));
  }
  final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('frame')));
  await t.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 2.0);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    await File('/downloads/$file').writeAsBytes(bytes!.buffer.asUint8List());
  });
  debugDisableShadows = true;
}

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
    adsDashboardLoader = ({int days = 14}) async => AdsDashboard.parse(_data('ads_dashboard.json'));
    adsDashboardCampaignsLoader = () async => AdsCampaigns.parse(_data('ads_campaigns.json'));
    adsCampaignsLoader = () async => AdsCampaigns.parse(_data('ads_campaigns.json'));
  });

  for (final mode in const [
    (Brightness.light, 'light'),
    (Brightness.dark, 'dark'),
  ]) {
    testWidgets('ads dashboard, ${mode.$2}', (t) async {
      await _shoot(t, const AdsDashboardScreen(), 'ads_dashboard_${mode.$2}.png', mode.$1);
    });
    testWidgets('ads campaigns, ${mode.$2}', (t) async {
      await _shoot(t, const AdsCampaignsScreen(), 'ads_campaigns_${mode.$2}.png', mode.$1);
    });
  }

  testWidgets('ads wallet, both themes', (t) async {
    final pricing = AdsCampaigns.parse(_data('ads_campaigns.json')).pricing;
    await _shoot(t, AdsWalletScreen(pricing: pricing), 'ads_wallet_light.png', Brightness.light);
    await _shoot(t, AdsWalletScreen(pricing: pricing), 'ads_wallet_dark.png', Brightness.dark);
  });
}
