import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show ValueNotifier, debugPrint;
import 'package:google_sign_in/google_sign_in.dart';

import 'functions.dart' show getDeviceInfo, sendAPIRequest;

/// Sign in and sign up with Google: the app half.
///
/// The client ID is deliberately not in the source. It arrives as a build define, so pointing the
/// app at a different OAuth client, or rotating one, is a line in the build command and never a
/// code change:
///
///     flutter build appbundle --dart-define=GOOGLE_WEB_CLIENT_ID=<id>.apps.googleusercontent.com
///
/// On Android this is the *web* client ID, passed to the plugin as serverClientId, because the ID
/// token the app sends to the site is issued to that client. With the define empty the button does
/// not render at all, so no build can offer a Google path it cannot finish.
const String kGoogleWebClientId =
    String.fromEnvironment('GOOGLE_WEB_CLIENT_ID', defaultValue: '');

/// Where the ID token is posted. One line to change when the site's route is settled.
/// The site answers with the same session payload a password sign-in returns: data.user and
/// data.token.
const String kGoogleSignInPath = 'auth/google';

/// The iOS client initiates the native flow; its reversed ID is the app's callback scheme.
const String kGoogleIosClientId =
    String.fromEnvironment('GOOGLE_IOS_CLIENT_ID', defaultValue: '');

/// The two platform IDs have different jobs: iOS native OAuth, and the web/server audience the
/// site verifies. Android keeps its existing server ID and uses its installed package identity.
({String? clientId, String serverClientId, bool ready}) googleClientConfiguration({
  required bool isIOS,
  String iosClientId = kGoogleIosClientId,
  String webClientId = kGoogleWebClientId,
}) => (
  clientId: isIOS ? iosClientId : null,
  serverClientId: webClientId,
  ready: webClientId.isNotEmpty && (!isIOS || iosClientId.isNotEmpty),
);

bool get googleSignInReady => googleClientConfiguration(isIOS: Platform.isIOS).ready;

/// What went wrong, in the terms the screens have to explain.
enum GoogleSignInProblem {
  /// The person closed the Google sheet.
  cancelled,

  /// The phone has no Google account to sign in with.
  noAccount,

  /// The site could not be reached, or did not answer.
  network,

  /// Google says this account already belongs to an account that has a password.
  linkedToPassword,

  /// Google says the address on this account is not verified.
  unverifiedEmail,

  /// The account itself has to be signed in again on this phone: Play Services answered
  /// "Account reauth failed" (status 16), which no retry inside the app can fix. The person has to
  /// re-add the Google account on the device, and telling them so is the whole fix.
  reauthRequired,

  /// The site has Google sign-in switched off.
  disabled,

  /// This build has no client ID, or the platform cannot show the flow.
  unavailable,

  /// Anything else, including a refusal from the site that it did not put in words.
  other,
}

class GoogleSignInOutcome {
  /// data.user and data.token, exactly what auth/signin returns on success.
  final Map<String, dynamic>? session;
  final GoogleSignInProblem? problem;

  /// The site's own words when it refused in words; shown instead of a generic line.
  final String? message;

  /// What Google's plugin actually said: its exception code and description.
  ///
  /// It is kept because the friendly sentence cannot tell a person closing the sheet from the
  /// plugin interrupting the flow on a configuration problem, and those two need opposite fixes.
  /// The button shows it in brackets and it goes to the log, so a report of "sign-in cancelled"
  /// stops being a guess.
  final String detail;

  const GoogleSignInOutcome.session(this.session)
      : problem = null,
        message = null,
        detail = '';

  const GoogleSignInOutcome.problem(this.problem, {this.message, this.detail = ''})
      : session = null;

  bool get ok => session != null;
}

/// Replaceable in tests: the POST to the site.
Future<Map<String, dynamic>> Function(String path, Map<String, dynamic> body)
    googleTokenExchange = (path, body) =>
        sendAPIRequest(path, method: 'POST', body: body, isAuth: false);

/// Replaceable in tests: the device details the site records with a session.
Future<Map<String, dynamic>> Function() googleDeviceInfo = getDeviceInfo;

/// Replaceable in tests: the native flow itself.
Future<GoogleSignInAccount> Function()? googleAuthenticateOverride;

/// Every step of a Google sign-in, in order, so a phone that fails can be read without a console.
///
/// The client's two phones answered "Account reauth failed" and nobody could tell which call
/// produced it: the native sheet, the quiet attempt, or the site. Each attempt writes one line here
/// with the path it took and what came back.
final ValueNotifier<List<String>> googleSignInLog = ValueNotifier<List<String>>(const []);

void _logGoogle(String line) {
  final next = [...googleSignInLog.value, line];
  googleSignInLog.value = next.length > 12 ? next.sublist(next.length - 12) : next;
  debugPrint('google: $line');
}

/// The quiet attempt: an account already signed in on the phone answers without a sheet. It is the
/// first thing tried because it cannot fail for the reason the sheet does.
Future<GoogleSignInAccount?> _attemptQuietly() async {
  try {
    final pending = GoogleSignIn.instance.attemptLightweightAuthentication();
    if (pending == null) return null;
    return await pending;
  } catch (e) {
    _logGoogle('quiet attempt failed: $e');
    return null;
  }
}

Future<void>? _initialising;

Future<void> _ensureInitialised() {
  final options = googleClientConfiguration(isIOS: Platform.isIOS);
  return _initialising ??= GoogleSignIn.instance.initialize(
    clientId: options.clientId,
    serverClientId: options.serverClientId,
  );
}

/// The plugin's failure, read as the screen's own vocabulary. Public so the mapping can be
/// tested without a phone, a Google account or a network.
GoogleSignInOutcome googleProblemFromException(GoogleSignInException e) {
  final said = (e.description ?? '').toLowerCase();
  /* the plugin's own words, carried to the screen and the log */
  final detail = '${e.code.name}: ${e.description ?? ''}'.trim();
  /* "Account reauth failed" arrives as a cancellation: Play Services refused to re-authenticate the
     account, which is a state of the account on the phone, not a person closing the sheet. It is
     checked before the code so the screen can say what to do instead of "cancelled". */
  if (said.contains('reauth')) {
    return GoogleSignInOutcome.problem(GoogleSignInProblem.reauthRequired, detail: detail);
  }
  switch (e.code) {
    case GoogleSignInExceptionCode.canceled:
    case GoogleSignInExceptionCode.interrupted:
      return GoogleSignInOutcome.problem(GoogleSignInProblem.cancelled, detail: detail);
    case GoogleSignInExceptionCode.clientConfigurationError:
    case GoogleSignInExceptionCode.providerConfigurationError:
      /* Android reports "there is no Google account on this phone" through the provider, so the
         description is the only thing that separates it from a misconfigured client */
      if (said.contains('no credential') ||
          said.contains('no account') ||
          said.contains('nocredential')) {
        return GoogleSignInOutcome.problem(GoogleSignInProblem.noAccount, detail: detail);
      }
      return GoogleSignInOutcome.problem(GoogleSignInProblem.unavailable, detail: detail);
    case GoogleSignInExceptionCode.uiUnavailable:
      return GoogleSignInOutcome.problem(GoogleSignInProblem.unavailable, detail: detail);
    case GoogleSignInExceptionCode.userMismatch:
    case GoogleSignInExceptionCode.unknownError:
      return GoogleSignInOutcome.problem(GoogleSignInProblem.other, detail: detail);
  }
}

/// One call into the native flow, with a single second try when the plugin reports the flow was
/// interrupted: Credential Manager interrupts for reasons that are gone a moment later, and a person
/// who tapped the button should not have to tap it twice.
Future<GoogleSignInAccount> _authenticateOnce() async {
  final run = googleAuthenticateOverride ?? GoogleSignIn.instance.authenticate;
  try {
    return await run();
  } on GoogleSignInException catch (e) {
    if (e.code != GoogleSignInExceptionCode.interrupted) rethrow;
    await Future<void>.delayed(const Duration(milliseconds: 400));
    return await run();
  }
}

/// The whole path: native Google sheet, ID token, the site, a session.
///
/// Nothing here decides what a screen shows; it says what happened and the caller says it in
/// Arabic.
Future<GoogleSignInOutcome> continueWithGoogle() async {
  if (!googleSignInReady) {
    return const GoogleSignInOutcome.problem(GoogleSignInProblem.unavailable);
  }
  try {
    await _ensureInitialised();
  } on GoogleSignInException catch (e) {
    return googleProblemFromException(e);
  } catch (_) {
    return const GoogleSignInOutcome.problem(GoogleSignInProblem.unavailable);
  }

  GoogleSignInAccount account;
  final quiet = await _attemptQuietly();
  if (quiet != null) {
    _logGoogle('quiet attempt: an account answered');
    account = quiet;
  } else {
  try {
    account = await _authenticateOnce();
    _logGoogle('sheet: answered');
  } on GoogleSignInException catch (e) {
    _logGoogle('sheet refused: ${e.code.name} ${e.description ?? ''}');
    return googleProblemFromException(e);
  } on UnsupportedError {
    _logGoogle('sheet: unsupported on this device');
    return const GoogleSignInOutcome.problem(GoogleSignInProblem.unavailable);
  } catch (e) {
    _logGoogle('sheet failed: $e');
    return const GoogleSignInOutcome.problem(GoogleSignInProblem.other);
  }
  }

  final token = account.authentication.idToken;
  if (token == null || token.isEmpty) {
    return const GoogleSignInOutcome.problem(GoogleSignInProblem.other);
  }

  Map<String, dynamic> response;
  try {
    final device = await googleDeviceInfo();
    response = await googleTokenExchange(kGoogleSignInPath, {
      'id_token': token,
      /* the same details auth/signin records, so a Google session is not a session without a
         device behind it */
      'device_name': '${device['name'] ?? ''}',
      'device_type': Platform.isAndroid ? 'A' : 'I',
      'device_os_version': '${device['systemVersion'] ?? ''}',
    });
  } catch (_) {
    return const GoogleSignInOutcome.problem(GoogleSignInProblem.network);
  }

  return sessionOutcomeFromResponse(response);
}

/// The ID token on its own, for a route that links an account instead of signing in.
///
/// The same native flow and the same audience: the site verifies `aud` on the token, so it has to
/// be issued to the web client. [serverClientId] lets the caller hand in the client the site itself
/// named (`google_client_id` in its settings answer); when it is empty the build define stands.
/// Google's plugin initialises once per process, so a second, different client cannot take over an
/// initialisation that already happened: the first one wins and the site's check stays the judge.
Future<({String? token, GoogleSignInProblem? problem, String? message})> googleIdToken({
  String? serverClientId,
}) async {
  final options = googleClientConfiguration(isIOS: Platform.isIOS);
  final client = (serverClientId ?? '').trim().isEmpty ? options.serverClientId : serverClientId!.trim();
  if (client.isEmpty || (Platform.isIOS && options.clientId == null)) {
    return (token: null, problem: GoogleSignInProblem.unavailable, message: null);
  }
  try {
    await (_initialising ??= GoogleSignIn.instance.initialize(
      clientId: options.clientId,
      serverClientId: client,
    ));
  } on GoogleSignInException catch (e) {
    final out = googleProblemFromException(e);
    return (token: null, problem: out.problem, message: out.message);
  } catch (_) {
    /* already initialised with another client: the existing configuration stands */
  }

  GoogleSignInAccount account;
  try {
    account = await (googleAuthenticateOverride ?? GoogleSignIn.instance.authenticate)();
  } on GoogleSignInException catch (e) {
    final out = googleProblemFromException(e);
    return (token: null, problem: out.problem, message: out.message);
  } on UnsupportedError {
    return (token: null, problem: GoogleSignInProblem.unavailable, message: null);
  } catch (_) {
    return (token: null, problem: GoogleSignInProblem.other, message: null);
  }
  final token = account.authentication.idToken;
  if (token == null || token.isEmpty) {
    return (token: null, problem: GoogleSignInProblem.other, message: null);
  }
  return (token: token, problem: null, message: null);
}

/// Reads the site's answer to the ID token. Pure, so the shapes the site can answer with are
/// tested without a phone, a Google account or a network.
GoogleSignInOutcome sessionOutcomeFromResponse(Map<String, dynamic> response) {
  final code = response['statusCode'];
  final body = response['body'];
  final map = body is Map ? Map<String, dynamic>.from(body) : const <String, dynamic>{};
  final data = map['data'] is Map ? Map<String, dynamic>.from(map['data'] as Map) : null;
  if (code == 200 && data != null && data['token'] != null && data['user'] is Map) {
    return GoogleSignInOutcome.session(data);
  }

  /* The site answers a refusal with {status: error, message: <Arabic>}. Its own words are kept and
     shown, because it knows more about the account than the app does; the status only decides
     which shape of problem this is, so a screen can add a hint where a hint helps. */
  final said = (map['message'] ?? map['error'])?.toString();
  final lower = (said ?? '').toLowerCase();
  if (code == 409 ||
      lower.contains('password') ||
      lower.contains('كلمة المرور') ||
      lower.contains('كلمة مرور')) {
    return GoogleSignInOutcome.problem(GoogleSignInProblem.linkedToPassword, message: said);
  }
  if (code == 403) {
    return GoogleSignInOutcome.problem(GoogleSignInProblem.unverifiedEmail, message: said);
  }
  if (code == 503) {
    return GoogleSignInOutcome.problem(GoogleSignInProblem.disabled, message: said);
  }
  /* 400 missing token and 401 bad token both mean the app's own hand-off failed rather than the
     person doing anything wrong, so they fall through to the generic line with the site's words */
  return GoogleSignInOutcome.problem(GoogleSignInProblem.other, message: said);
}
