import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/utilities/play_billing_setup.dart';

/// The four named packs stand in only while the site's product route is not there.
void main() {
  tearDown(() {
    playPacksRequest = () async => await Future.value(<String, dynamic>{});
  });

  test('a missing route offers the four named packs', () async {
    playPacksRequest = () async => {'statusCode': 404, 'body': {'status': 'error', 'message': '404 Not Found'}};
    final packs = await fetchPlayPacks();
    expect(packs.map((p) => p.productId).toList(),
        ['wallet_pack_50', 'wallet_pack_100', 'wallet_pack_250', 'wallet_pack_500']);
    expect(packs.map((p) => p.credit).toList(), [50, 100, 250, 500]);
    expect(packs.every((p) => p.currency == 'EGP'), isTrue);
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
