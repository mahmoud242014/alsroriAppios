import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/screens/feed/developer_portal_screen.dart';

/// The developer portal is the site's own pages behind a one-use nonce.
///
/// The screen itself is a webview, which cannot be rendered in a widget test without the platform
/// view, so what is proven here is the address, the answer's shape, and the bounce to sign-in.
void main() {
  test('the portal path is built with a leading slash either way', () {
    expect(developerPortalUrl('/developers'), 'https://alsrori.com/developers');
    expect(developerPortalUrl('developers'), 'https://alsrori.com/developers');
    expect(developerPortalUrl('/developers/edit/17'), 'https://alsrori.com/developers/edit/17');
    expect(developerPortalUrl(''), 'https://alsrori.com/developers');
    expect(developerPortalUrl('   '), 'https://alsrori.com/developers');
  });

  test('the signed-in address comes from the answer, and only when it is there', () {
    expect(
        ssoUrlFrom({
          'statusCode': 200,
          'body': {
            'status': 'success',
            'data': {'sso_token': 'a' * 64, 'url': 'https://alsrori.com/developers?sso_token=abc'}
          }
        }),
        'https://alsrori.com/developers?sso_token=abc');
    expect(ssoUrlFrom({'statusCode': 500, 'body': {}}), isNull);
    expect(ssoUrlFrom({'statusCode': 200, 'body': {'data': {'sso_token': 'x'}}}), isNull,
        reason: 'a token without an address is not a page to open');
  });

  test('a bounce to the site sign-in is recognised, so one new nonce is minted', () {
    expect(isSiteSignIn('https://alsrori.com/signin?redirect=/developers'), isTrue);
    expect(isSiteSignIn('https://alsrori.com/google-signin'), isTrue);
    expect(isSiteSignIn('https://alsrori.com/login'), isTrue);
    expect(isSiteSignIn('https://alsrori.com/developers/apps'), isFalse);
    expect(isSiteSignIn('https://alsrori.com/developers/edit/17'), isFalse);
  });
}
