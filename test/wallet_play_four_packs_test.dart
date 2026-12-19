import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/screens/feed/wallet_play_packs.dart';
import 'package:alsrori_app/utilities/play_billing.dart';
import 'package:alsrori_app/utilities/play_billing_setup.dart';

import 'support/app_fonts.dart';

class _Disk extends AssetLoader {
  const _Disk();
  @override
  Future<Map<String, dynamic>?> load(String path, Locale locale) async =>
      Map<String, dynamic>.from(jsonDecode(
          await File('$path/${locale.languageCode}-${locale.countryCode}.json')
              .readAsString()) as Map);
}

class _Product {
  final String id, price, title;
  _Product(this.id, this.price, this.title);
}

class _Gateway implements BillingGateway {
  final bought = <String>[];
  final consumed = <BillingPurchase>[];
  final _events = StreamController<BillingPurchase>.broadcast();
  List<Object> products = [
    _Product('wallet_pack_50', 'ج.م\u00a067.00', 'شحن 50 رصيد'),
    _Product('wallet_pack_100', 'ج.م\u00a0134.00', 'شحن 100 رصيد'),
    _Product('wallet_pack_250', 'ج.م\u00a0335.00', 'شحن 250 رصيد'),
    _Product('wallet_pack_500', 'ج.م\u00a0671.00', 'شحن 500 رصيد'),
  ];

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
  Future<bool> buy(String id) async {
    bought.add(id);
    return true;
  }

  @override
  Future<void> consume(BillingPurchase p) async => consumed.add(p);
  @override
  Future<void> restore() async {}
  @override
  Stream<BillingPurchase> get purchases => _events.stream;
  void emit(BillingPurchase p) => _events.add(p);
}

PlayBilling _billing(_Gateway g, Future<SiteAnswer> Function(Map<String, String>) verify) =>
    PlayBilling(gateway: g, packs: () async => kDefaultPlayPacks, verify: verify);

void main() {
  setUpAll(() async {
    await loadAppFonts();
    await loadIconFont();
    SharedPreferences.setMockInitialValues({'x-lang': 'ar'});
    await EasyLocalization.ensureInitialized();
  });

  testWidgets('the four packs at Play prices, then a refused purchase', (t) async {
    t.view.physicalSize = const Size(412 * 3, 892 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);

    final g = _Gateway();
    var credited = 0;
    final billing = _billing(g, (f) async => const SiteAnswer(409, {
          'status': 'error',
          'message': 'هذه العملية تخص حسابًا آخر',
        }));

    await t.pumpWidget(EasyLocalization(
      supportedLocales: const [Locale('ar', 'SA')],
      path: 'assets/translations',
      assetLoader: const _Disk(),
      fallbackLocale: const Locale('ar', 'SA'),
      startLocale: const Locale('ar', 'SA'),
      child: Builder(builder: (context) {
        return RepaintBoundary(
          key: const ValueKey('frame'),
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: ThemeData.light(),
            locale: context.locale,
            localizationsDelegates: context.localizationDelegates,
            supportedLocales: context.supportedLocales,
            home: Directionality(
              textDirection: ui.TextDirection.rtl,
              child: Scaffold(
                body: WalletPlayPacksSheet(billing: billing, onCredited: (_) => credited++),
              ),
            ),
          ),
        );
      }),
    ));
    /* the localization bundle is read from disk, so the tree needs real time inside runAsync
       before WidgetsApp builds its first route */
    for (var i = 0; i < 40 && find.byKey(const Key('play_pack_wallet_pack_50')).evaluate().isEmpty; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 30)));
      await t.pump(const Duration(milliseconds: 60));
    }
    for (final id in ['wallet_pack_50', 'wallet_pack_100', 'wallet_pack_250', 'wallet_pack_500']) {
      expect(find.byKey(Key('play_pack_$id')), findsOneWidget);
    }
    expect(find.text('شحن 500 رصيد'), findsOneWidget, reason: 'Play\'s own product title');
    expect(find.text('ج.م\u00a0671.00'), findsOneWidget, reason: 'Play\'s own price');
    /* Play's Egypt prices are above the credit, so every row carries the credit as a second line */
    expect(find.byKey(const Key('play_credit_wallet_pack_500')), findsOneWidget);

    final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('frame')));
    await t.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2.0);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await File('/downloads/wallet_play_packs.png').writeAsBytes(bytes!.buffer.asUint8List());
    });

    // buy 100, Google answers, the site refuses
    await t.tap(find.byKey(const Key('play_pack_wallet_pack_100')));
    await t.pump();
    expect(g.bought, ['wallet_pack_100']);
    g.emit(const BillingPurchase(productId: 'wallet_pack_100', token: 'tok-1', orderId: 'GPA.1'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 200));
    expect(find.byKey(const Key('play_packs_problem')), findsOneWidget);
    expect(find.text('هذه العملية تخص حسابًا آخر'), findsOneWidget);
    expect(credited, 0, reason: 'a refusal must not credit');
    expect(g.consumed, isEmpty, reason: 'a refused purchase must not be consumed');
  });
}
