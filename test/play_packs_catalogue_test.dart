import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/utilities/play_billing_setup.dart';

/// The named packs stand in only while the site's pack route is not there.
void main() {
  tearDown(() {
    playPacksRequest = () async => await Future.value(<String, dynamic>{});
  });

  test('a missing route offers the named packs, without a price of its own', () async {
    playPacksRequest = () async => {'statusCode': 404, 'body': {'status': 'error', 'message': '404 Not Found'}};
    final packs = await fetchPlayPacks();
    expect(packs.map((p) => p.productId).toList(), [
      'wallet_pack_10',
      'wallet_pack_25',
      'wallet_pack_50',
      'wallet_pack_100',
      'wallet_pack_250',
      'wallet_pack_500'
    ]);
    expect(packs.map((p) => p.credit).toList(), [10, 25, 50, 100, 250, 500]);
    expect(packs.every((p) => p.currency == 'EGP'), isTrue);
    expect(packs.every((p) => p.price == null), isTrue,
        reason: 'the stand-in list carries ids, not prices: the site owns the price');
  });

  test('the site price list gives credit and price, and the product id follows the credit', () async {
    playPacksRequest = () async => {
          'statusCode': 200,
          'body': {
            'status': 'success',
            'data': [
              {'credit': 10, 'price': 13.5, 'currency': 'EGP'},
              {'credit': 25, 'price': 33.5, 'currency': 'EGP'},
            ]
          }
        };
    final packs = await fetchPlayPacks();
    expect(packs.map((p) => p.productId).toList(), ['wallet_pack_10', 'wallet_pack_25']);
    expect(packs.map((p) => p.credit).toList(), [10, 25]);
    expect(packs.map((p) => p.price).toList(), [13.5, 33.5]);
  });

  test('a pack that names its product keeps that name', () async {
    playPacksRequest = () async => {
          'statusCode': 200,
          'body': {
            'status': 'success',
            'data': [
              {'product_id': 'wallet_50', 'credit': 55, 'price': 67, 'currency': 'EGP'},
            ]
          }
        };
    final packs = await fetchPlayPacks();
    expect(packs.single.productId, 'wallet_50');
    expect(packs.single.credit, 55);
    expect(packs.single.price, 67);
  });

  test('a site list wins over the named packs', () async {
    playPacksRequest = () async => {
          'statusCode': 200,
          'body': {
            'status': 'success',
            'data': [
              {'product_id': 'wallet_50', 'credit': 55, 'currency': 'EGP'},
            ]
          }
        };
    final packs = await fetchPlayPacks();
    expect(packs.length, 1);
    expect(packs.first.productId, 'wallet_50');
    expect(packs.first.credit, 55);
  });

  test('a site that answers with nothing for sale offers nothing', () async {
    playPacksRequest = () async => {'statusCode': 200, 'body': {'status': 'success', 'data': []}};
    expect(await fetchPlayPacks(), isEmpty);
  });
}
