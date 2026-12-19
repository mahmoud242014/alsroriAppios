@Tags(['live'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/utilities/functions.dart' show sendAPIRequest, setSharedPref;
import 'package:alsrori_app/utilities/market_cart_api.dart';

/// A real run of the market's cart, address book and unpaid checkout against the live site,
/// through the app's own HTTP layer - the same headers, the same client, the same parsing the
/// screens use.
///
/// It is skipped unless the credentials are handed in through the environment, so a normal test
/// run never touches the site:
///
///   ALR_LIVE_USER=... ALR_LIVE_PASS=... ALR_LIVE_POST=<post id> \
///     flutter test test/live_market_run_test.dart
///
/// It creates an address, edits it, deletes it, and leaves one unpaid order behind for the site
/// worker to remove. It does not pay anything.
void main() {
  final user = Platform.environment['ALR_LIVE_USER'] ?? '';
  final pass = Platform.environment['ALR_LIVE_PASS'] ?? '';
  final post = Platform.environment['ALR_LIVE_POST'] ?? '';
  final live = user.isNotEmpty && pass.isNotEmpty && post.isNotEmpty;

  test('the live market run', () async {
    SharedPreferences.setMockInitialValues({'x-lang': 'ar'});

    /* sign in exactly as the app does */
    final signin = await sendAPIRequest('auth/signin', method: 'POST', body: {
      'username_email': user,
      'password': pass,
      'device_name': 'live-market-run',
      'device_type': 'A',
      'device_os_version': 'test',
    });
    final data = signin['body'] is Map ? signin['body']['data'] : null;
    final token = data is Map ? '${data['token']}' : '';
    if (token.isEmpty) {
      fail('sign-in refused: ${signin['body']}');
    }
    final me = data['user'] is Map ? data['user'] as Map : const {};
    print('SIGNED IN user_id=${me['user_id']} name=${me['user_name']}');
    await setSharedPref('x-auth-token', token);

    final api = MarketCartApi();

    /* 1. the balance before anything */
    print('BALANCE BEFORE ${await api.balance()}');

    /* 2. the cart */
    final added = await api.add(post);
    print('CART AFTER ADD count=${added.count} total=${added.totalFormatted}');
    for (final l in added.lines) {
      print('  LINE post=${l.postId} name=${l.name} price=${l.priceFormatted} '
          'qty=${l.quantity} line=${l.lineTotalFormatted} stock=${l.stock}');
    }
    final reread = await api.cart();
    print('CART REREAD count=${reread.count} total=${reread.totalFormatted}');

    /* 3. the address book */
    final before = await api.addresses();
    print('ADDRESSES BEFORE ${before.length}');
    final afterInsert = await api.insertAddress({
      'title': 'عنوان اختبار التطبيق',
      'country': 'EG',
      'city': 'القاهرة',
      'zip_code': '11511',
      'phone': '+201000000000',
      'address': 'عنوان اختبار التطبيق',
    });
    final address = afterInsert.where((a) => a.title == 'عنوان اختبار التطبيق').toList();
    print('ADDRESSES AFTER INSERT ${afterInsert.length} '
        'ids=${afterInsert.map((a) => a.id).join(",")}');
    if (address.isEmpty) fail('the address was not in the list after insert');
    final addressId = address.first.id;
    print('ADDRESS ID $addressId line=${address.first.line}');

    final edited = await api.updateAddress(addressId, {
      'title': 'عنوان اختبار التطبيق',
      'country': 'EG',
      'city': 'القاهرة',
      'zip_code': '11511',
      'phone': '+201000000000',
      'address': 'عنوان اختبار التطبيق - معدل',
    });
    print('ADDRESS AFTER EDIT ${edited.where((a) => a.id == addressId).map((a) => a.line)}');

    /* 4. checkout: an unpaid order, no money moved */
    final checkout = await api.checkout(addressId);
    print('CHECKOUT collection=${checkout.collectionId} orders=${checkout.orderIds.join(",")} '
        'total=${checkout.totalFormatted} payment_required=${checkout.paymentRequired}');

    /* 5. the order the site made, read back through the app's own order route */
    if (checkout.orderIds.isNotEmpty) {
      final order = await sendAPIRequest('market/order',
          queryParameters: {'id': checkout.orderIds.first});
      final body = order['body'] is Map ? order['body'] as Map : const {};
      final d = body['data'] is Map ? body['data'] as Map : const {};
      print('ORDER ${checkout.orderIds.first} status=${d['status']} '
          'sub_total=${d['sub_total']} is_payment_done=${d['is_payment_done']} '
          'tracking_number=${d['tracking_number']} tracking_link=${d['tracking_link']}');
    }

    /* 6. delete the address again, so only the order is left behind */
    final afterDelete = await api.deleteAddress(addressId);
    print('ADDRESSES AFTER DELETE ${afterDelete.length}');

    print('BALANCE AFTER ${await api.balance()}');
  }, skip: live ? false : 'no live credentials in the environment');
}
