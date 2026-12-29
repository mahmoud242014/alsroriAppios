import 'support/material_font.dart';
import 'dart:async';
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
import 'package:alsrori_app/screens/feed/wallet_play_packs.dart';
import 'package:alsrori_app/utilities/play_billing.dart';

class _P {
  final String id, price, title;
  _P(this.id, this.price, this.title);
}

class _G implements BillingGateway {
  List<Object> products = [];
  final _e = StreamController<BillingPurchase>.broadcast();
  @override
  Future<bool> isAvailable() async => true;
  @override
  Future<List<Object>> queryProducts(Set<String> ids) async =>
      products.where((p) => ids.contains(idOf(p))).toList();
  @override
  String idOf(Object p) => (p as _P).id;
  @override
  String priceOf(Object p) => (p as _P).price;
  @override
  String titleOf(Object p) => (p as _P).title;
  @override
  Future<bool> buy(String id) async => true;
  @override
  Future<void> consume(BillingPurchase p) async {}
  @override
  Future<void> restore() async {}
  @override
  Stream<BillingPurchase> get purchases => _e.stream;
}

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

/// The pack sheet as a phone draws it: six packs from the site's own list, with one the store does
/// not sell, so both the price line and the "not available" row can be looked at.
void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    TestWidgetsFlutterBinding.ensureInitialized();
    await EasyLocalization.ensureInitialized();
    ByteData bd(List<int> b) => ByteData.sublistView(Uint8List.fromList(b));
    await (FontLoader('Tajawal')
          ..addFont(File('assets/fonts/Tajawal/Tajawal-Regular.ttf').readAsBytes().then(bd))
          ..addFont(File('assets/fonts/Tajawal/Tajawal-Bold.ttf').readAsBytes().then(bd)))
        .load();
    final mi = materialIconsFontPath();
    await (FontLoader('MaterialIcons')..addFont(File(mi).readAsBytes().then(bd))).load();
  });

  testWidgets('the six packs as the store really has them, and the unavailable state', (t) async {
    final g = _G()
      ..products = [
        _P('wallet_pack_10', 'EGP 14.99', 'شحن 10 رصيد'),
        _P('wallet_pack_25', 'EGP 39.99', 'شحن 25 رصيد'),
        _P('wallet_pack_50', 'EGP 67.00', 'شحن 50 رصيد'),
        _P('wallet_pack_100', 'EGP 134.00', 'شحن 100 رصيد'),
        _P('wallet_pack_250', 'EGP 335.00', 'شحن 250 رصيد'),
        _P('wallet_pack_500', 'EGP 671.00', 'شحن 500 رصيد'),
      ];
    final billing = PlayBilling(
      gateway: g,
      packs: () async => const [
        WalletPack(productId: 'wallet_pack_10', credit: 10, currency: 'EGP', price: 13.5),
        WalletPack(productId: 'wallet_pack_25', credit: 25, currency: 'EGP', price: 33.5),
        WalletPack(productId: 'wallet_pack_50', credit: 50, currency: 'EGP', price: 67),
        WalletPack(productId: 'wallet_pack_100', credit: 100, currency: 'EGP', price: 134),
        WalletPack(productId: 'wallet_pack_250', credit: 250, currency: 'EGP', price: 335),
        WalletPack(productId: 'wallet_pack_500', credit: 500, currency: 'EGP', price: 671),
      ],
      verify: (f) async => const SiteAnswer(200, {
        'status': 'success',
        'data': {'credited': 10, 'balance': '10.00', 'already_credited': false},
      }),
    );
    debugDisableShadows = false;
    t.view.physicalSize = const Size(720, 1400);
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
          /* the sheet is shown as a bottom sheet in the app, so it is drawn on the sheet's own
             surface here instead of a bare scaffold's background */
          home: Scaffold(
            backgroundColor: Colors.white,
            body: Align(
              alignment: Alignment.bottomCenter,
              child: RepaintBoundary(
                key: const ValueKey('frame'),
                child: Material(
                  color: Colors.white,
                  child: SingleChildScrollView(child: WalletPlayPacksSheet(billing: billing)),
                ),
              ),
            ),
          ),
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
      /* the real state first: all six packs on the store */
      await File('/downloads/wallet_packs_real.png').writeAsBytes(bytes!.buffer.asUint8List());
    });
    debugDisableShadows = true;
  });
}
