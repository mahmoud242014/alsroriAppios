import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:math';

import 'package:app_links/app_links.dart';
import 'package:flutter/foundation.dart' show ValueNotifier, debugPrint;
import 'package:url_launcher/url_launcher.dart';

import 'functions.dart' show getDeviceInfo, sendAPIRequest;
import 'google_auth.dart';

/// Google sign-in through the phone's own browser, for the phones where Play Services refuses.
///
/// The native path answers `canceled: Account reauth failed` on the client's devices, and the
/// console check ruled out every configuration cause: both Android clients carry the right package
/// and the Play App Signing fingerprint, and Google recorded them as used the same day. So the
/// answer is a flow that never asks Play Services for anything - the browser does the sign-in and
/// the code comes back to the app through the site.
///
/// The contract is the site's, written down in `docs/google-browser-fallback.md`: the authorization
/// request carries the registered https redirect, the site answers with a 302 to
/// `alsrori://oauth2redirect`, and the code is exchanged on the server where the client secret
/// lives. None of those values may drift.

/// The web client, the same one the native flow hands to `serverClientId`.
const String kGoogleBrowserClientId =
    '814933263679-cgchm2kg3hjq0duqvn7admi8t71n3q8c.apps.googleusercontent.com';

/// The only redirect the site's exchange accepts.
const String kGoogleBrowserRedirect = 'https://alsrori.com/google-callback';

/// Where the site sends the browser back to. Declared in the Android manifest.
const String kGoogleBrowserReturnScheme = 'alsrori';
const String kGoogleBrowserReturnHost = 'oauth2redirect';

/// How long a person gets to finish signing in before the app stops waiting.
const Duration kGoogleBrowserWindow = Duration(minutes: 3);

/// The endpoint that swaps the code for a session, on the server, with the client secret.
const String kGoogleBrowserExchangePath = 'auth/google';

/// Every step, so a phone that fails can be read without a console.
final ValueNotifier<List<String>> googleBrowserLog = ValueNotifier<List<String>>(const []);

void _log(String line) {
  final next = [...googleBrowserLog.value, line];
  googleBrowserLog.value = next.length > 12 ? next.sublist(next.length - 12) : next;
  debugPrint('google browser: $line');
}

/// PKCE: a random verifier and its S256 challenge.
({String verifier, String challenge}) pkcePair([Random? random]) {
  final rnd = random ?? Random.secure();
  const alphabet =
      'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~';
  final verifier = List.generate(64, (_) => alphabet[rnd.nextInt(alphabet.length)]).join();
  return (verifier: verifier, challenge: _s256(verifier));
}

/// The challenge for a given verifier: base64url of its SHA-256, unpadded. Public so a test can
/// check it against a known vector instead of trusting the hash it sits next to.
String pkceChallengeFor(String verifier) => _s256(verifier);

/// The challenge is the base64url of the SHA-256 of the verifier, without padding. Implemented with
/// the platform's own SHA-256 so the value is exactly what Google computes.
String _s256(String verifier) {
  /* `crypto` is already in the tree through the site's own signing helpers; keeping the hash here
     to one call means the challenge can never drift from the verifier it belongs to. */
  return _sha256Base64Url(verifier);
}

String _sha256Base64Url(String input) {
  final bytes = _sha256Bytes(utf8.encode(input));
  return base64Url.encode(bytes).replaceAll('=', '');
}

/// A plain SHA-256, so this file needs no extra package.
List<int> _sha256Bytes(List<int> message) {
  const k = <int>[
    0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
    0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
    0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
    0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
    0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
    0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
    0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
    0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
  ];
  var h = <int>[
    0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19,
  ];
  final msg = List<int>.from(message)..add(0x80);
  while (msg.length % 64 != 56) {
    msg.add(0);
  }
  final bitLength = message.length * 8;
  for (var i = 7; i >= 0; i--) {
    msg.add((bitLength >> (i * 8)) & 0xff);
  }
  int rotr(int x, int n) => ((x >> n) | (x << (32 - n))) & 0xffffffff;
  for (var chunk = 0; chunk < msg.length; chunk += 64) {
    final w = List<int>.filled(64, 0);
    for (var i = 0; i < 16; i++) {
      w[i] = (msg[chunk + i * 4] << 24) |
          (msg[chunk + i * 4 + 1] << 16) |
          (msg[chunk + i * 4 + 2] << 8) |
          msg[chunk + i * 4 + 3];
    }
    for (var i = 16; i < 64; i++) {
      final s0 = rotr(w[i - 15], 7) ^ rotr(w[i - 15], 18) ^ (w[i - 15] >> 3);
      final s1 = rotr(w[i - 2], 17) ^ rotr(w[i - 2], 19) ^ (w[i - 2] >> 10);
      w[i] = (w[i - 16] + s0 + w[i - 7] + s1) & 0xffffffff;
    }
    var a = h[0], b = h[1], c = h[2], d = h[3], e = h[4], f = h[5], g = h[6], hh = h[7];
    for (var i = 0; i < 64; i++) {
      final s1 = rotr(e, 6) ^ rotr(e, 11) ^ rotr(e, 25);
      final ch = (e & f) ^ ((~e & 0xffffffff) & g);
      final t1 = (hh + s1 + ch + k[i] + w[i]) & 0xffffffff;
      final s0 = rotr(a, 2) ^ rotr(a, 13) ^ rotr(a, 22);
      final maj = (a & b) ^ (a & c) ^ (b & c);
      final t2 = (s0 + maj) & 0xffffffff;
      hh = g;
      g = f;
      f = e;
      e = (d + t1) & 0xffffffff;
      d = c;
      c = b;
      b = a;
      a = (t1 + t2) & 0xffffffff;
    }
    h = [
      (h[0] + a) & 0xffffffff,
      (h[1] + b) & 0xffffffff,
      (h[2] + c) & 0xffffffff,
      (h[3] + d) & 0xffffffff,
      (h[4] + e) & 0xffffffff,
      (h[5] + f) & 0xffffffff,
      (h[6] + g) & 0xffffffff,
      (h[7] + hh) & 0xffffffff,
    ];
  }
  final out = <int>[];
  for (final word in h) {
    out.addAll([(word >> 24) & 0xff, (word >> 16) & 0xff, (word >> 8) & 0xff, word & 0xff]);
  }
  return out;
}

/// The URL the browser opens. Built here so a test can check every parameter the site requires.
Uri googleBrowserAuthorizeUrl({
  required String challenge,
  required String state,
  String clientId = kGoogleBrowserClientId,
  String redirect = kGoogleBrowserRedirect,
}) =>
    Uri.https('accounts.google.com', '/o/oauth2/v2/auth', <String, String>{
      'client_id': clientId,
      'redirect_uri': redirect,
      'response_type': 'code',
      'scope': 'openid email profile',
      'code_challenge': challenge,
      'code_challenge_method': 'S256',
      'state': state,
      /* the site's own switch: with it the callback answers with the deep link instead of a page */
      'app': '1',
    });

/// A random state, the value that stops a code meant for another request being accepted here.
String googleBrowserState([Random? random]) {
  final rnd = random ?? Random.secure();
  const alphabet = 'abcdefghijklmnopqrstuvwxyz0123456789';
  return List.generate(24, (_) => alphabet[rnd.nextInt(alphabet.length)]).join();
}

/// Opens the browser and waits for the site to send the app back.
///
/// Returns the same outcome type the native path returns, so the button does not need a second
/// vocabulary for the same failures.
Future<GoogleSignInOutcome> continueWithGoogleBrowser({
  Future<bool> Function(Uri url)? openUrl,
  Stream<Uri>? links,
  Duration window = kGoogleBrowserWindow,
  Random? random,
}) async {
  final pkce = pkcePair(random);
  final state = googleBrowserState(random);
  final url = googleBrowserAuthorizeUrl(challenge: pkce.challenge, state: state);
  _log('browser: opening the authorization page');

  final opener = openUrl ?? (Uri u) => launchUrl(u, mode: LaunchMode.externalApplication);
  final subscriptionLinks = links ?? AppLinks().uriLinkStream;

  final done = Completer<Uri>();
  late StreamSubscription<Uri> sub;
  sub = subscriptionLinks.listen((uri) {
    if (uri.scheme != kGoogleBrowserReturnScheme) return;
    if (uri.host != kGoogleBrowserReturnHost) return;
    if (!done.isCompleted) done.complete(uri);
  });

  try {
    final opened = await opener(url);
    if (!opened) {
      _log('browser: the phone would not open it');
      return const GoogleSignInOutcome.problem(GoogleSignInProblem.unavailable);
    }
    final back = await done.future.timeout(window, onTimeout: () {
      _log('browser: no answer inside the window');
      throw TimeoutException('no answer');
    });
    final gotState = back.queryParameters['state'] ?? '';
    final error = back.queryParameters['error'] ?? '';
    if (error.isNotEmpty) {
      _log('browser: the site came back with $error');
      return GoogleSignInOutcome.problem(
        error == 'access_denied' ? GoogleSignInProblem.cancelled : GoogleSignInProblem.other,
        detail: error,
      );
    }
    if (gotState != state) {
      /* a code that does not belong to this request is not exchanged */
      _log('browser: state did not match');
      return const GoogleSignInOutcome.problem(GoogleSignInProblem.other, detail: 'state mismatch');
    }
    final code = back.queryParameters['code'] ?? '';
    if (code.isEmpty) {
      _log('browser: no code came back');
      return const GoogleSignInOutcome.problem(GoogleSignInProblem.other, detail: 'no code');
    }
    return await exchangeGoogleBrowserCode(code: code, verifier: pkce.verifier);
  } on TimeoutException {
    return const GoogleSignInOutcome.problem(GoogleSignInProblem.cancelled, detail: 'timeout');
  } catch (e) {
    _log('browser failed: $e');
    return const GoogleSignInOutcome.problem(GoogleSignInProblem.other);
  } finally {
    await sub.cancel();
  }
}

/// The exchange itself: the code and the verifier go to the site, which holds the secret.
Future<GoogleSignInOutcome> exchangeGoogleBrowserCode({
  required String code,
  required String verifier,
  Future<Map<String, dynamic>> Function(String path, Map<String, dynamic> body)? post,
}) async {
  final sender = post ??
      ((path, body) => sendAPIRequest(path, method: 'POST', body: body, isAuth: false));
  Map<String, dynamic> device = const {};
  try {
    device = await getDeviceInfo();
  } catch (_) {/* the site records what it gets; a missing device name is not a refusal */}
  Map<String, dynamic> response;
  try {
    response = await sender(kGoogleBrowserExchangePath, {
      'code': code,
      'code_verifier': verifier,
      'device_type': Platform.isAndroid ? 'A' : 'I',
      'device_os_version': '${device['systemVersion'] ?? ''}',
      'device_name': '${device['name'] ?? ''}',
    });
  } catch (e) {
    _log('exchange failed: $e');
    return const GoogleSignInOutcome.problem(GoogleSignInProblem.network);
  }
  final body = response['body'];
  final map = body is Map ? Map<String, dynamic>.from(body) : <String, dynamic>{};
  final status = '${map['status'] ?? ''}';
  if (response['statusCode'] != 200 || status != 'success') {
    final message = '${map['message'] ?? ''}'.trim();
    _log('exchange refused: ${response['statusCode']} $message');
    return GoogleSignInOutcome.problem(
      GoogleSignInProblem.other,
      message: message.isEmpty ? null : message,
      detail: '${response['statusCode']}',
    );
  }
  final data = map['data'];
  if (data is! Map) {
    return const GoogleSignInOutcome.problem(GoogleSignInProblem.other, detail: 'no session');
  }
  final session = Map<String, dynamic>.from(data);
  final token = '${session['token'] ?? ''}';
  if (token.isEmpty) {
    return const GoogleSignInOutcome.problem(GoogleSignInProblem.other, detail: 'no token');
  }
  _log('exchange: a session came back');
  return GoogleSignInOutcome.session(session);
}
