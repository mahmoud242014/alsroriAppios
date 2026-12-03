import 'package:flutter_test/flutter_test.dart';
import 'package:alsrori_app/screens/feed/ad_campaign_screens.dart' show setWalletCaps;
import 'package:alsrori_app/screens/feed/money_gifts.dart' show moneyStatusFetcher;
import 'package:alsrori_app/screens/feed/explore_screen.dart';

void main() {
  setUp(() {
    setWalletCaps({'ads_write': true, 'transfer': true, 'convert': true});
    moneyStatusFetcher = (path) async => {'statusCode': 200, 'body': {'data': {'ads_app_enabled': 1, 'transfers_app_enabled': 1}}};
  });
  test('server UTC time is shown in the given local offset, labelled', () {
    expect(walletLocalTime('2026-11-29 00:15:27', offsetOverride: const Duration(hours: 2)), '2026-11-29 02:15:27 UTC+02:00');
    expect(walletLocalTime('2026-11-29 23:30:00', offsetOverride: const Duration(hours: 5, minutes: 30)), '2026-11-30 05:00:00 UTC+05:30');
    expect(walletLocalTime('2026-11-29 00:15:27', offsetOverride: const Duration(hours: -5)), '2026-11-28 19:15:27 UTC-05:00');
    expect(walletLocalTime('not a date'), 'not a date');
  });
}
