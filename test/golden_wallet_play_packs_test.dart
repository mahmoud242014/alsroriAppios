import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/screens/feed/wallet_play_packs.dart';
import 'package:alsrori_app/utilities/play_billing.dart';

/// The Play pack sheet as a person meets it on Android, in Arabic, at a phone width. The price is
/// Play's string and the credit is the site's number, so the golden is the only way to see that
/// the two read as one row and that the Arabic label fits.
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

class _Product {
  final String id, price, title;
  _Product(this.id, this.price, this.title);
}

class _Gateway implements BillingGateway {
  final List<Object> products;
  final _events = StreamController<BillingPurchase>.broadcast();
  _Gateway(this.products);
  void emit(BillingPurchase p) => _events.add(p);
  @override
  Future<bool> isAvailable() async => true;
  @override
  Future<List<Object>> queryProducts(Set<String> ids) async =>
      products.where((p) => ids.contains(idOf(p))).toList();
  @override
  String idOf(Object p) => (p as _Product).id;
  @override
  String priceOf(Object p) => (p as _Product).price;
  @override
  String titleOf(Object p) => (p as _Product).title;
  @override
  Future<bool> buy(String id) async => true;
  @override
  Future<void> consume(BillingPurchase p) async {}
  @override
  Future<void> restore() async {}
  @override
  Stream<BillingPurchase> get purchases => _events.stream;
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    ByteData bd(List<int> b) => ByteData.sublistView(Uint8List.fromList(b));
    await (FontLoader('Tajawal')
          ..addFont(File('assets/fonts/Tajawal/Tajawal-Regular.ttf').readAsBytes().then(bd))
          ..addFont(File('assets/fonts/Tajawal/Tajawal-Bold.ttf').readAsBytes().then(bd)))
        .load();
    await (FontLoader('Roboto')
          ..addFont(File('assets/fonts/Tajawal/Tajawal-Regular.ttf').readAsBytes().then(bd))
          ..addFont(File('assets/fonts/Tajawal/Tajawal-Bold.ttf').readAsBytes().then(bd)))
        .load();
    final mi =
        '${Platform.environment['HOME']}/alsrori/flutter335/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf';
    await (FontLoader('MaterialIcons')..addFont(File(mi).readAsBytes().then(bd))).load();
  });

  Widget wrap(Widget home) => EasyLocalization(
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
            theme: ThemeData(
                brightness: Brightness.dark,
                fontFamily: 'Tajawal',
                useMaterial3: true,
                colorSchemeSeed: Colors.indigo),
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              /* a bottom sheet over its scrim, at the sheet's own height: the golden has to show
                 the thing a person sees, not the sheet floating in an empty screen */
              body: Stack(children: [
                const Positioned.fill(child: ColoredBox(color: Colors.black54)),
                Align(
                  alignment: Alignment.bottomCenter,
                  child: Builder(
                    builder: (inner) => Material(
                      color: Theme.of(inner).colorScheme.surface,
                      child: home,
                    ),
                  ),
                ),
              ]),
            ),
          ),
        ),
      );

  testWidgets('the pack sheet in Arabic at 412 wide', (tester) async {
    await EasyLocalization.ensureInitialized();
    tester.view.physicalSize = const Size(412, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final gateway = _Gateway([
      _Product('wallet_pack_50', 'EGP 50.00', '50 EGP'),
      _Product('wallet_pack_100', 'EGP 100.00', '100 EGP'),
      _Product('wallet_pack_250', 'EGP 250.00', '250 EGP'),
      _Product('wallet_pack_500', 'EGP 500.00', '500 EGP'),
    ]);
    final billing = PlayBilling(
      gateway: gateway,
      packs: () async => const [
        WalletPack(productId: 'wallet_pack_50', credit: 50, currency: 'EGP'),
        WalletPack(productId: 'wallet_pack_100', credit: 100, currency: 'EGP'),
        WalletPack(productId: 'wallet_pack_250', credit: 250, currency: 'EGP'),
        WalletPack(productId: 'wallet_pack_500', credit: 500, currency: 'EGP'),
      ],
      verify: (f) async => const SiteAnswer(200, {'status': 'success', 'data': {'credited': 100}}),
    );

    /* the translations load from disk, and a real file read does not complete inside the fake
       clock: runAsync lets it finish, then the tree is pumped normally so the golden is a settled
       frame rather than a loading placeholder */
    await tester.runAsync(() async {
      await tester.pumpWidget(wrap(WalletPlayPacksSheet(billing: billing)));
      await Future<void>.delayed(const Duration(milliseconds: 400));
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    await expectLater(find.byType(WalletPlayPacksSheet),
        matchesGoldenFile('goldens/wallet_play_packs_ar_412.png'));
  });

  Future<void> render(WidgetTester tester, PlayBilling billing) async {
    await EasyLocalization.ensureInitialized();
    tester.view.physicalSize = const Size(412, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.runAsync(() async {
      await tester.pumpWidget(wrap(WalletPlayPacksSheet(billing: billing)));
      await Future<void>.delayed(const Duration(milliseconds: 400));
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
  }

  testWidgets('the empty state: nothing the site and the store both know', (tester) async {
    final billing = PlayBilling(
      gateway: _Gateway(const []),
      packs: () async => const [WalletPack(productId: 'wallet_pack_100', credit: 100, currency: 'EGP')],
      verify: (f) async => const SiteAnswer(200, {'status': 'success', 'data': {'credited': 100}}),
    );
    await render(tester, billing);
    await expectLater(find.byType(Scaffold), matchesGoldenFile('goldens/wallet_play_packs_empty_ar_412.png'));
  });

  testWidgets('the refusal state: the site\'s own words under the message', (tester) async {
    final gateway = _Gateway([_Product('wallet_pack_100', 'EGP 100.00', '100 EGP')]);
    final billing = PlayBilling(
      gateway: gateway,
      packs: () async => const [WalletPack(productId: 'wallet_pack_100', credit: 100, currency: 'EGP')],
      verify: (f) async => const SiteAnswer(400, {'message': 'the purchase could not be confirmed'}),
    );
    await render(tester, billing);
    gateway.emit(const BillingPurchase(productId: 'wallet_pack_100', token: 'tok', orderId: 'GPA.1'));
    await tester.pumpAndSettle();
    await expectLater(find.byType(Scaffold), matchesGoldenFile('goldens/wallet_play_packs_refused_ar_412.png'));
  });
}
