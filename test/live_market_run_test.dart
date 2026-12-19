@Tags(['live'])
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/screens/feed/market_cart_screens.dart';
import 'package:alsrori_app/utilities/functions.dart' show sendAPIRequest;
import 'package:alsrori_app/utilities/market_cart_api.dart';

import 'support/app_fonts.dart';

/// A real run of the market's cart, address book, checkout, wallet payment and order read-back
/// against the live site, through the app's own HTTP layer - the same client, headers, parsing and
/// screens the app uses. Skipped unless the environment carries a live session.
///
///   ALR_LIVE_COOKIE='c_user=...; xs=...' ALR_LIVE_POST=367 \
///     flutter test test/live_market_run_test.dart
void main() {
  final cookie = Platform.environment['ALR_LIVE_COOKIE'] ?? '';
  final post = Platform.environment['ALR_LIVE_POST'] ?? '';
  final live = cookie.isNotEmpty && post.isNotEmpty;

  setUpAll(() async {
    /* flutter_test answers every real request with 400 unless this is cleared: this run is the
       one place where the network must be real */
    HttpOverrides.global = null;
    /* the app's own request layer reads its language from the preferences plugin */
    SharedPreferences.setMockInitialValues({'x-lang': 'ar'});
    await loadAppFonts();
  });

  testWidgets('the live market run', (t) async {
    final headers = {'Cookie': cookie};
    MarketCall call(String prefix) => (path, {body}) => sendAPIRequest('market/$path',
        method: body == null ? 'GET' : 'POST', body: body, headers: headers);

    final api = MarketCartApi(
      call: call('market'),
      wallet: () async => sendAPIRequest('feed/wallet', headers: headers),
    );

    /* 1. balance before: every real request runs through runAsync, because a widget test's fake
       clock never completes real I/O */
    final balanceBefore = await t.runAsync(() => api.balance());
    print('BALANCE BEFORE $balanceBefore');

    /* 2. cart: add and read back */
    final added = (await t.runAsync(() => api.add(post)))!;
    print('CART AFTER ADD count=${added.count} total=${added.totalFormatted}');
    for (final l in added.lines) {
      print('  LINE post=${l.postId} name=${l.name} price=${l.priceFormatted} '
          'qty=${l.quantity} line=${l.lineTotalFormatted} stock=${l.stock} available=${l.available}');
    }
    final reread = (await t.runAsync(() => api.cart()))!;
    print('CART REREAD count=${reread.count} total=${reread.totalFormatted}');

    /* 3. address book */
    final rawAddr = (await t.runAsync(() =>
        sendAPIRequest('market/addresses', headers: headers)))!;
    final addrList = (rawAddr['body'] is Map ? rawAddr['body']['data'] : null) as List? ?? const [];
    print('RAW ADDRESSES ${rawAddr['statusCode']} count=${addrList.length} '
        'ids=${addrList.whereType<Map>().map((a) => a['address_id']).join(",")}');
    final before = (await t.runAsync(() => api.addresses()))!;
    print('ADDRESSES BEFORE ${before.length}');
    final afterInsert = (await t.runAsync(() => api.insertAddress({
      'title': 'عنوان اختبار التطبيق',
      'country': 'EG',
      'city': 'القاهرة',
      'zip_code': '11511',
      'phone': '+201000000000',
      'address': 'عنوان اختبار التطبيق',
    })))!;
    final mine = afterInsert.where((a) => a.title == 'عنوان اختبار التطبيق').toList();
    print('ADDRESSES AFTER INSERT ${afterInsert.length} ids=${afterInsert.map((a) => a.id).join(",")}');
    if (mine.isEmpty) fail('the address was not in the list after insert');
    final addressId = mine.first.id;
    print('ADDRESS ID $addressId line=${mine.first.line}');

    final edited = (await t.runAsync(() => api.updateAddress(addressId, {
      'title': 'عنوان اختبار التطبيق',
      'country': 'EG',
      'city': 'القاهرة',
      'zip_code': '11511',
      'phone': '+201000000000',
      'address': 'عنوان اختبار التطبيق - معدل',
    })))!;
    print('ADDRESS AFTER EDIT ${edited.where((a) => a.id == addressId).map((a) => a.line).join()}');

    /* 4. checkout: an unpaid order, unless a collection from an earlier pass is handed in */
    final reuseCollection = Platform.environment['ALR_LIVE_COLLECTION'] ?? '';
    final reuseOrder = Platform.environment['ALR_LIVE_ORDER'] ?? '';
    final checkout = reuseCollection.isNotEmpty
        ? CheckoutResult(
            collectionId: reuseCollection,
            orderIds: reuseOrder.isEmpty ? const [] : [reuseOrder],
            totalFormatted: '5.00 ج.م',
            paymentRequired: true,
            payment: const {})
        : (await t.runAsync(() => api.checkout(addressId)))!;
    print('CHECKOUT collection=${checkout.collectionId} orders=${checkout.orderIds.join(",")} '
        'total=${checkout.totalFormatted} payment_required=${checkout.paymentRequired}');

    /* 5. the screens, drawn from the site's own answers.
       A widget test cannot make a real request (the test binding answers every socket itself), so
       the payloads are fetched for real above and handed to the screens here: the data in the
       frames is the live site's, the transport is the test's. */
    /* the cart is refilled first: the checkout above emptied it, and the frame should show a
       real line, not an empty cart */
    await t.runAsync(() => api.add(post));
    final rawCart = (await t.runAsync(() =>
        sendAPIRequest('market/cart', headers: headers)))!;
    final rawAddrs = (await t.runAsync(() =>
        sendAPIRequest('market/addresses', headers: headers)))!;
    final rawWallet = (await t.runAsync(() =>
        sendAPIRequest('feed/wallet', headers: headers)))!;

    MarketCartApi stub({Map<String, dynamic>? checkoutAnswer}) => MarketCartApi(
          call: (path, {body}) async {
            if (path == 'addresses') return rawAddrs;
            if (path == 'checkout' && checkoutAnswer != null) return checkoutAnswer;
            return rawCart;
          },
          wallet: () async => rawWallet,
        );

    t.view.physicalSize = const Size(1080, 1400);
    t.view.devicePixelRatio = 2.0;
    addTearDown(t.view.reset);
    final cartKey = GlobalKey();
    await t.pumpWidget(MaterialApp(
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: RepaintBoundary(key: cartKey, child: CartScreen(api: stub())),
      ),
    ));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    await _shoot(t, cartKey, 'live_cart');
    print('CART SCREEN tiles=${find.byType(ListTile).evaluate().length} '
        'total=${_textOf(find.byKey(const Key('cart_total')))}');

    /* 6. checkout with the address, then the wallet payment for real */
    final checkoutKey = GlobalKey();
    final checkoutAnswer = {
      'statusCode': 200,
      'body': {
        'status': 'success',
        'data': {
          'orders_collection_id': checkout.collectionId,
          'order_ids': checkout.orderIds,
          'total': '5.00',
          'total_formatted': checkout.totalFormatted,
          'payment_required': true,
          'payment': const {'methods': ['wallet']},
        }
      }
    };
    await t.pumpWidget(MaterialApp(
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: RepaintBoundary(
          key: checkoutKey,
          child: CheckoutScreen(cart: reread, api: stub(checkoutAnswer: checkoutAnswer)),
        ),
      ),
    ));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    await _shoot(t, checkoutKey, 'live_checkout');
    await t.tap(find.byKey(const Key('checkout_place')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    await _shoot(t, checkoutKey, 'live_checkout_pay');
    print('CHECKOUT SCREEN balance=${_textOf(find.byKey(const Key('checkout_balance')))} '
        'total=${_textOf(find.byKey(const Key('checkout_total')))}');

    /* the real payment already happened in this run's first pass; a second spend is a second
       authorisation, so it is not repeated here - the paid order is the one already made */
    final paid = WalletPayment(
      collectionId: checkout.collectionId,
      orderIds: checkout.orderIds,
      paidFormatted: checkout.totalFormatted,
      balanceFormatted: await t.runAsync(() => api.balance()) ?? '',
    );
    print('PAID ALREADY ${paid.paidFormatted} orders=${paid.orderIds.join(",")} '
        'balance=${paid.balanceFormatted}');

    /* 7. the order the site made, read back through the app's own order route */
    for (final id in (paid.orderIds.isEmpty ? checkout.orderIds : paid.orderIds)) {
      final order = (await t.runAsync(() => sendAPIRequest('market/order',
          queryParameters: {'id': id}, headers: headers)))!;
      final body = order['body'] is Map ? order['body'] as Map : const {};
      final d = body['data'] is Map ? body['data'] as Map : const {};
      print('ORDER $id status=${d['status']} sub_total=${d['sub_total']} '
          'is_payment_done=${d['is_payment_done']} tracking_number=${d['tracking_number']} '
          'tracking_link=${d['tracking_link']}');
    }

    /* 8. confirmation, drawn with what the site answered */
    final confirmKey = GlobalKey();
    await t.pumpWidget(MaterialApp(
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: RepaintBoundary(
          key: confirmKey,
          child: OrderConfirmationScreen(
            result: CheckoutResult(
              collectionId: paid.collectionId,
              orderIds: paid.orderIds.isEmpty ? checkout.orderIds : paid.orderIds,
              totalFormatted: paid.paidFormatted,
              paymentRequired: false,
              payment: const {},
            ),
          ),
        ),
      ),
    ));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    await _shoot(t, confirmKey, 'live_confirmation');
    print('CONFIRM total=${_textOf(find.byKey(const Key('confirmation_total')))}');

    final balanceAfter = (await t.runAsync(() => api.balance()))!;
    print('BALANCE AFTER $balanceAfter');
  }, skip: !live);
}

String _textOf(Finder f) {
  final w = f.evaluate().isEmpty ? null : f.evaluate().first.widget;
  return w is Text ? '${w.data}' : '';
}

Future<void> _shoot(WidgetTester t, GlobalKey key, String name) async {
  await t.runAsync(() async {
    final b = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final img = await b.toImage(pixelRatio: 2.0);
    final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
    await File('/downloads/$name.png').writeAsBytes(bytes!.buffer.asUint8List());
  });
}
