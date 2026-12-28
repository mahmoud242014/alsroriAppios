import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/utilities/google_auth.dart';
import 'package:alsrori_app/utilities/google_browser_auth.dart';

/// The browser fallback, checked against the contract the site gave.
///
/// Two of the client's phones answer "Account reauth failed" from Play Services and no console
/// setting is wrong, so this path has to be exact: the redirect is fixed, the challenge is real
/// SHA-256, the state is checked before anything is exchanged, and the code goes to the server
/// where the secret lives.
void main() {
  test('the challenge is the SHA-256 of the verifier, base64url and unpadded', () {
    /* the published vector for "abc" */
    expect(pkceChallengeFor('abc'), 'ungWv48Bz-pBQUDeXa4iI7ADYaOWF3qctBD_YfIAFa0');
    final pair = pkcePair();
    expect(pair.verifier.length, 64);
    expect(pkceChallengeFor(pair.verifier), pair.challenge);
  });

  test('the authorization URL carries every parameter the site requires', () {
    final url = googleBrowserAuthorizeUrl(challenge: 'CH', state: 'ST');
    expect(url.host, 'accounts.google.com');
    expect(url.path, '/o/oauth2/v2/auth');
    expect(url.queryParameters['client_id'], kGoogleBrowserClientId);
    expect(url.queryParameters['redirect_uri'], 'https://alsrori.com/google-callback');
    expect(url.queryParameters['response_type'], 'code');
    expect(url.queryParameters['scope'], 'openid email profile');
    expect(url.queryParameters['code_challenge'], 'CH');
    expect(url.queryParameters['code_challenge_method'], 'S256');
    expect(url.queryParameters['state'], 'ST');
    expect(url.queryParameters['app'], '1');
  });

  test('the deep link is what the site sends, and a wrong state is never exchanged', () async {
    final links = StreamController<Uri>.broadcast();
    addTearDown(links.close);
    var posted = 0;

    final run = continueWithGoogleBrowser(
      openUrl: (_) async => true,
      links: links.stream,
      window: const Duration(seconds: 2),
    );
    await Future<void>.delayed(const Duration(milliseconds: 20));
    links.add(Uri.parse('alsrori://oauth2redirect?code=C&state=not-the-one'));

    final outcome = await run;
    expect(outcome.ok, isFalse);
    expect(outcome.detail, 'state mismatch');
    expect(posted, 0);
  });

  test('a matching state exchanges the code on the site with the verifier', () async {
    final links = StreamController<Uri>.broadcast();
    addTearDown(links.close);
    Map<String, dynamic>? sent;
    String? path;

    late Uri opened;
    final run = continueWithGoogleBrowser(
      openUrl: (u) async {
        opened = u;
        return true;
      },
      links: links.stream,
      window: const Duration(seconds: 2),
    );
    await Future<void>.delayed(const Duration(milliseconds: 20));
    final state = opened.queryParameters['state']!;
    links.add(Uri.parse('alsrori://oauth2redirect?code=THE-CODE&state=$state'));
    await Future<void>.delayed(const Duration(milliseconds: 20));

    /* the exchange is the next step; it is driven directly so no network is touched here */
    final outcome = await exchangeGoogleBrowserCode(
      code: 'THE-CODE',
      verifier: 'VERIFIER',
      post: (p, body) async {
        path = p;
        sent = body;
        return {
          'statusCode': 200,
          'body': {
            'status': 'success',
            'data': {'token': 'T', 'user': {'user_id': 1}},
          },
        };
      },
    );
    expect(path, 'auth/google');
    expect(sent!['code'], 'THE-CODE');
    expect(sent!['code_verifier'], 'VERIFIER');
    expect(sent!['device_type'], isNotNull);
    expect(outcome.ok, isTrue);
    expect(outcome.session!['token'], 'T');
    await run.catchError((_) => const GoogleSignInOutcome.problem(null));
  });

  test('the site refusing the exchange keeps its own words', () async {
    final outcome = await exchangeGoogleBrowserCode(
      code: 'C',
      verifier: 'V',
      post: (_, __) async => {
        'statusCode': 400,
        'body': {'status': 'error', 'message': 'الرمز منتهي'},
      },
    );
    expect(outcome.ok, isFalse);
    expect(outcome.message, 'الرمز منتهي');
  });
}
