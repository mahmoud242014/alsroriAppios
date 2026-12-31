import 'dart:async';
import '../providers/identity_provider.dart' show activePageId;
import 'session_expired.dart';
import 'dart:io';
import 'dart:typed_data';
import 'dart:convert';
import 'package:flutter/material.dart';

// Import Third Party Packages
import 'package:http/http.dart' as http;
import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:auto_route/auto_route.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:onesignal_flutter/onesignal_flutter.dart';
import 'package:permission_handler/permission_handler.dart';

import 'push/call_push.dart';
import 'push/push_registration.dart';
import 'chunk_upload.dart' show uploadChunked, describeUploadError;
import 'image_compress.dart'
    show shouldTryImageCompression, imageTargetFor, compressForUpload, pickUploadFile;
import 'direct_upload.dart' show uploadDirect, UploadTooLarge;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import 'package:logger/logger.dart';
import 'package:flutter_image_gallery_saver/flutter_image_gallery_saver.dart';
import 'package:flutter_html/flutter_html.dart';
import 'package:html_unescape/html_unescape.dart';
import 'package:image_picker/image_picker.dart';
import 'package:video_thumbnail/video_thumbnail.dart';

// Import App Files
import '../common/config.dart' as config;
import '../routes/router.dart';
import '../routes/router.gr.dart';
import '../providers/system_provider.dart';
import '../providers/user_provider.dart';
import '../widgets/snackbar.dart';
import '../widgets/push_banner.dart';
import 'money_text.dart';
import 'push/push_route.dart';
import 'push/push_service.dart';
import 'site_link.dart';

// decodeHtmlEntities
final HtmlUnescape _htmlUnescape = HtmlUnescape();

/// The site stores text HTML-escaped, and some of it has been escaped twice on the way (a bio that
/// reads "I&amp;#039;m" is "I&#039;m" escaped once more). One pass leaves the second layer visible, so
/// this decodes until the text stops changing, with a hard stop so a string that cannot settle
/// never loops. Decoding only ever produces text: the result is never parsed as markup here, and
/// every caller shows it in a plain Text.
String _decodeEntities(String? text) {
  if (text == null || text.isEmpty) return text ?? '';
  var out = text;
  for (var i = 0; i < 3; i++) {
    final next = _htmlUnescape.convert(out).toString();
    if (next == out) break;
    out = next;
  }
  return out;
}

/// Every string the site writes and the app draws goes through here: entities decoded, line
/// breaks kept as real newlines, and markup removed. See [plainText] for why the markup goes.
String decodeHtmlEntities(String? text) => plainText(text);

/// The site writes some text with HTML in it: `nl2br` turns a message's newlines into `<br>`,
/// the editor leaves `</br>` behind, and a post body arrives with `<p>`/`<div>` around it. Shown
/// in a plain Text those tags are visible as characters - the client's message read
/// "استني </br> بقى عشان حوار الـ call" - so every user-written string is flattened here before it
/// is drawn: entities decoded, line breaks kept as real newlines, and every other tag removed.
/// Decoding runs again after the tags go, because an escaped tag (`&lt;br/&gt;`) is a tag too.
final RegExp _lineBreakTag = RegExp(r'<\s*/?\s*br\s*/?\s*>|<\s*/?\s*p\s*>|<\s*/?\s*div\s*>',
    caseSensitive: false);
/* a tag starts with a name, never with a space or a digit: "5 < 6 and 7 > 3" is arithmetic, not
   markup, and losing half of a sentence to a loose pattern is worse than leaving a stray "<" */
final RegExp _anyTag = RegExp(r'<\s*/?\s*[a-zA-Z][^<>]{0,400}>');
final RegExp _trailingSpace = RegExp(r'[ \t]+$', multiLine: true);
final RegExp _manyBreaks = RegExp(r'\n{3,}');
final RegExp _spaceAroundBreak = RegExp(r'[ \t]*\n[ \t]*');

String plainText(String? text) {
  if (text == null || text.isEmpty) return text ?? '';
  var out = text;
  for (var i = 0; i < 3; i++) {
    final next = _decodeEntities(out)
        .replaceAll(_lineBreakTag, '\n')
        .replaceAll(_anyTag, '');
    if (next == out) break;
    out = next;
  }
  return out
      .replaceAll('\r\n', '\n')
      .replaceAll(_spaceAroundBreak, '\n')
      .replaceAll(_trailingSpace, '')
      .replaceAll(_manyBreaks, '\n\n')
      .trim();
}

/// One place that turns any string the site sent into text the app can draw.
///
/// The site writes some of its fields as HTML for its own templates: a balance arrives as
/// `<span dir="ltr">988,655.00</span>`, a campaign title as `hearts&amp;`, a body with `<br>`.
/// Drawn in a Text those characters are visible, and an unclosed tag inside an Arabic sentence
/// also breaks the line into a column of single letters. Every field that comes from the server
/// goes through here before it is drawn, so the fix is one function instead of one screen.
final RegExp _cutTagFragment = RegExp(
    r'(?:span|div|p|b|i|em|strong|a|ul|ol|li|h[1-6])\b(?:\s+[a-zA-Z_-]+\s*=\s*"[^"]*")*\s*/?>',
    caseSensitive: false);

String cleanServerText(dynamic value) {
  if (value == null) return '';
  final text = plainText('$value');
  if (text.isEmpty) return '';
  /* a tag the site left half-written (`span dir="ltr">988,655.00`) loses its opening bracket on
     the way, so the fragment survives as words; the leftover attribute words are dropped here
     rather than shown to the member */
  var out = text.replaceAll(RegExp(r'\s+'), ' ').trim();
  /* A fragment whose opening bracket was cut still reads `span dir="ltr">999.00`, in the middle of
     a sentence. Only a tag name followed by real attribute syntax is removed, so an ordinary word
     that happens to start with "b" or "i" is never touched. */
  out = out.replaceAll(_cutTagFragment, '');
  out = out.replaceAll(RegExp(r'</?[^<>]{0,60}>'), '');
  out = out.replaceAll(RegExp(r'^[>\s]+'), '');
  /* U+FFFD is what a byte the site broke turns into; it carries no text, and printing it shows a
     replacement box in the middle of a name */
  out = out.replaceAll('\uFFFD', '');
  return out.trim();
}

/// A number the site sent, whether it came as a number, as `"1,000.00"`, or wrapped in markup.
num? serverNumber(dynamic value) {
  if (value is num) return value;
  if (value == null) return null;
  final text = cleanServerText(value);
  final match = RegExp(r'-?\d[\d,]*(?:\.\d+)?').firstMatch(text);
  if (match == null) return null;
  return num.tryParse(match.group(0)!.replaceAll(',', ''));
}

/// A money field the site sent: the number when it can be read, so the app formats it itself
/// (grouped, with the symbol the site uses), and the site's own cleaned words when it cannot.
String serverMoneyText(dynamic value, {String symbol = '', dynamic formatted}) {
  final sample = cleanServerText(formatted ?? value);
  final number = serverNumber(value) ?? serverNumber(formatted);
  if (number == null) return sample;
  var sym = symbolOf(sample);
  if (sym.isEmpty) sym = cleanServerText(symbol);
  if (sym.isEmpty) sym = MoneyFormat.symbol;
  return moneyWith(number, normalizeCurrency(sym));
}

/// The text of one chat message, from whichever field the site actually filled.
///
/// Some answers carry `message_decoded`, others only `text`, and a preview field can hold a
/// shortened copy of the body. Reading every candidate and keeping the longest one means a
/// shortened preview can never stand in for the message, and a field that is missing or is not a
/// string can never render as a single letter. Entities are decoded here so a message shows the
/// same way it does everywhere else in the app.
String chatMessageText(Map message) {
  var best = '';
  for (final key in const ['message_decoded', 'text', 'message']) {
    final v = message[key];
    String s;
    if (v is String) {
      s = v;
    } else if (v is List) {
      s = v.whereType<String>().join();
    } else {
      continue;
    }
    if (s.isEmpty) continue;
    final decoded = plainText(s);
    if (decoded.length > best.length) best = decoded;
  }
  return best;
}

// Logger
final Logger logger = Logger(
  printer: PrettyPrinter(
    methodCount: 0,
    colors: false,
  ),
);

// initOneSignal
String? _lastNotificationId;

/// Starts the push transport and wires what a notification does. Safe when no
/// app id is configured: [pushService] then never touches the SDK.
Future<void> initOneSignal(AppRouter appRouter) async {
  await pushService.start();
  pushService.onTap((message) async {
    if (_lastNotificationId != null && _lastNotificationId == message.id) return;
    _lastNotificationId = message.id;
    /* a call that arrived while the phone was away rings the same screen the socket rings: tapping
       it must not also open the conversation the call was started from */
    if (await ringFromPush(appRouter, message.data)) return;
    await applyPushTarget(
      appRouter,
      routeForPush(launchUrl: message.launchUrl, data: message.data),
    );
  });
  pushService.onForeground((message) async {
    /* the call push rings instead of drawing a banner over it */
    if (await ringFromPush(appRouter, message.data)) return;
    PushBanners.show(message);
  });
}

// getOneSignalId
/// The device's push id, asking for permission first when [askPermission] is
/// true. Null when push is off for this build or the device has not registered
/// yet; callers must treat null as "not available", never as an error.
Future<String?> getOneSignalId({bool askPermission = true}) async {
  /* starting is idempotent, and asking only once the SDK is up is what keeps a first frame that
     beats main()'s initOneSignal from turning into a silent never-asked */
  await pushService.start();
  if (!pushService.isStarted) return null;
  if (askPermission) await pushService.requestPermission();
  return pushService.deviceId();
}

/// Sends this device's push id to the site, retrying a refused or dropped write instead of
/// losing it. Records the outcome in [pushRegistrationState] so a screen can show it.
Future<bool> sendPushIdToSite(String id,
    {Future<Map<String, dynamic>> Function(String id)? post,
    List<Duration> backoff = const [Duration(seconds: 1), Duration(seconds: 2)]}) async {
  final send = post ??
      (i) => sendAPIRequest('user/onesignal',
          method: 'POST', body: {'onesignal_id': i});
  pushRegistrationState.value = PushRegistrationState.sending;
  for (var attempt = 1; attempt <= pushIdWriteAttempts; attempt++) {
    try {
      final r = await send(id);
      if (r['statusCode'] == 200) {
        pushRegistrationState.value = PushRegistrationState.sent;
        return true;
      }
    } catch (_) {}
    if (attempt < pushIdWriteAttempts && backoff.isNotEmpty) {
      final i = attempt - 1;
      await Future<void>.delayed(backoff[i < backoff.length ? i : backoff.length - 1]);
    }
  }
  pushRegistrationState.value = PushRegistrationState.failed;
  return false;
}

/// Whether the phone currently allows this app's notifications, without prompting.
Future<bool> pushPermissionGranted() async {
  try {
    return await pushService.hasPermission();
  } catch (_) {
    return false;
  }
}

/// Opens the phone's own notification settings for this app, so a refused permission can be
/// changed without hunting through the settings app.
Future<void> openNotificationSettings() async {
  try {
    await openAppSettings();
  } catch (_) {}
}

// goHome
dynamic goHome(WidgetRef ref, {context, returnRoute = false}) {
  final $system = ref.watch(systemProvider);
  final $user = ref.watch(userProvider);
  /* check registration type */
  if ($system['registration_type'] == 'paid' && int.parse($user['user_group']) > 1 && !isTrue($user['user_subscribed'])) {
    if (returnRoute) return const PackagesRoute();
    AutoRouter.of(context).replaceAll([const PackagesRoute()]);
  }
  /* check user activated */
  else if (isTrue($system['activation_enabled']) && !isTrue($user['user_activated'])) {
    if (returnRoute) return const ActivationRoute();
    AutoRouter.of(context).replaceAll([const ActivationRoute()]);
  }
  /* check if getted started */
  else if (isTrue($system['getting_started']) && !isTrue($user['user_started'])) {
    if (returnRoute) return const GettingStartedRoute();
    AutoRouter.of(context).replaceAll([const GettingStartedRoute()]);
  }
  /* check user approval */
  else if (isTrue($system['users_approval_enabled']) && !isTrue($user['user_approved']) && int.parse($user['user_group']) >= 3) {
    if (returnRoute) return const ApprovalRoute();
    AutoRouter.of(context).replaceAll([const ApprovalRoute()]);
  }
  /* redirect to main screen */
  else {
    if (returnRoute) return MainRoute();
    AutoRouter.of(context).replaceAll([MainRoute()]);
  }
  return null;
}

/// The site's own words for a refused request, and a clear sentence when it sent none.
///
/// The acting-page check answers 403 before anything is written. That answer is shown as it comes -
/// the page is not the member's - and is never turned into a quiet fallback that pretends the write
/// went through under the person's own name.
String refusalText(Map<String, dynamic> response) {
  final b = response['body'];
  if (b is Map) {
    final m = (b['message'] ?? b['error'])?.toString().trim() ?? '';
    if (m.isNotEmpty) return m;
  }
  /* 401/403/404 carry a JSON body too, so the message above is the site's own words. These are
     only for the case where it sent nothing at all. */
  if (response['statusCode'] == 403) return tr('This page is not one of your pages, so nothing was done.');
  if (response['statusCode'] == 404) return tr('This service is not available right now.');
  return tr('Not confirmed. Check before trying again.');
}

/// The site's own contract for acting as a page: the header `X-Acting-Page` on every request,
/// absent while the person speaks. A page that is not the member's answers 403 before anything is
/// written, and that answer is shown as it comes - never replaced by a quiet fallback.
Map<String, String> actingPageHeaders([String? page]) {
  final id = (page ?? activePageId).trim();
  return id.isEmpty ? const <String, String>{} : <String, String>{'X-Acting-Page': id};
}

// getSecureHeaders
Map<String, String> getSecureHeaders() {
  final timestamp = (DateTime.now().millisecondsSinceEpoch ~/ 1000).toString();
  final key = utf8.encode(config.apiSecret);
  final message = utf8.encode(timestamp);
  final hmacSha256 = Hmac(sha256, key);
  final digest = hmacSha256.convert(message);
  return {
    "Content-Type": "application/json",
    "x-api-key": config.apiKey,
    "x-timestamp": timestamp,
    "x-signature": digest.toString(),
  };
}

// sendAPIRequest
Future<Map<String, dynamic>> sendAPIRequest(
  String endpoint, {
  String method = 'GET',
  bool isAuth = true,
  Map<String, String>? headers,
  Map<String, dynamic>? body,
  /// Send the body as application/x-www-form-urlencoded instead of JSON. The site's upload routes
  /// read $_POST and ignore a JSON body outright, so anything posting to them needs this.
  bool form = false,
  Map<String, dynamic>? queryParameters,
  List<String>? files,
  /// Bytes handed to the connection so far, and the request's total: the upload bar's source.
  void Function(int sent, int total)? onSendProgress,
  /// Completing this future stops the request where it is (package:http's abort).
  Future<void>? abortTrigger,
  /// How long one request may take before it is reported as stalled. Null keeps the old
  /// behaviour (wait forever), which is only right for a request nobody is watching.
  Duration? timeout,
  /// Hand back the body exactly as the site sent it. The upload route answers with a bare path
  /// (`photos/2026/12/alsrori_<hash>.jpg`), and reading that as an object is what turned a
  /// successful upload into "upload failed".
  bool rawBody = false,
}) async {
  http.Response response;
  final sensitiveExchange = endpoint == 'live/rtc' || endpoint == 'auth/google';
  Map<String, String> initHeaders = getSecureHeaders();
  initHeaders['x-lang'] = await getSharedPref('x-lang') ?? "";
  if (isAuth) {
    initHeaders['x-auth-token'] = await getSharedPref('x-auth-token') ?? "";
  }
  initHeaders.addAll(actingPageHeaders());
  Uri uri = Uri.parse('${config.apiBaseURL}/$endpoint').replace(queryParameters: queryParameters);
  if (config.debugEnabled) {
    logger.i('Request ➜ $method $uri');
    if (body != null && !sensitiveExchange) logger.i('Body ➜ ${JsonEncoder.withIndent('  ').convert(body)}');
  }
  Future<http.Response> perform() async {
  switch (method) {
    case 'POST':
      response = await http.post(
        uri,
        headers: {
          ...initHeaders,
          if (form) 'Content-Type': 'application/x-www-form-urlencoded',
          ...?headers,
        },
        body: form ? (body ?? const <String, String>{}) : jsonEncode(body),
      );
      break;

    case 'DELETE':
      response = await http.delete(
        uri,
        headers: {
          ...initHeaders,
          ...?headers,
        },
        body: jsonEncode(body),
      );
      break;

    case 'PUT':
      response = await http.put(
        uri,
        headers: {
          ...initHeaders,
          ...?headers,
        },
        body: jsonEncode(body),
      );
      break;

    case 'UPLOAD':
      var request = _ProgressMultipartRequest('POST', uri,
          abortTrigger: abortTrigger, onProgress: onSendProgress);
      request.headers.addAll(initHeaders);
      if (headers != null) request.headers.addAll(headers);
      request.fields.addAll(body! as Map<String, String>);
      if (files != null) {
        for (var file in files) {
          request.files.add(await http.MultipartFile.fromPath('file', file));
        }
      }
      var streamedResponse = await request.send();
      response = await http.Response.fromStream(streamedResponse);
      break;

    default:
      response = await http.get(
        uri,
        headers: {
          ...initHeaders,
          ...?headers,
        },
      );
      break;
  }
  return response;
  }

  response = timeout == null ? await perform() : await perform().timeout(timeout);
  if (config.debugEnabled) {
    logger.i('Response Status ➜ ${response.statusCode}');
    if (!sensitiveExchange) logger.i('Response Body ➜ ${response.body}');
  }
  final dynamic decoded;
  if (rawBody) {
    decoded = response.body;
  } else if (sensitiveExchange) {
    try {
      decoded = jsonDecode(response.body);
    } on FormatException {
      throw const FormatException('Invalid response from authentication endpoint');
    }
  } else {
    decoded = decodeAPIResponse(response);
  }
  /* reads only: show the site's resized copy where it sends one (never touches writes/uploads) */
  if (method == 'GET') useThumbs(decoded);
  /* a 401 that says the member is not signed in ends the session: the phone goes back to sign-in
     instead of staying on a screen where every action fails. The sign-in call itself is never one
     of these - it answers 401 for a wrong password - and neither is the token exchange. */
  if (isAuth &&
      saysNotSignedIn(response.statusCode, decoded) &&
      !_neverSignsOut.contains(endpoint)) {
    unawaited(endExpiredSession());
  }
  return {
    "statusCode": response.statusCode,
    "body": decoded,
  };
}

/// Calls whose 401 is not an ended session.
///
/// The sign-in routes answer 401 for wrong credentials, and the token exchanges answer 401 for a
/// code that no longer works; signing the phone out over those would be wrong.
const Set<String> _neverSignsOut = {
  'auth/signin',
  'auth/signup',
  'auth/forget',
  'auth/reset',
  'auth/google',
  'live/rtc',
};

/// What a response that is not JSON means, in one line a screen can show: the status, the type the
/// host sent, and a short look at the body. A host error page, an empty reply and a proxy timeout
/// all used to reach the caller as a thrown FormatException with no information in it.
String nonJsonAnswer(int statusCode, String? contentType, String body) {
  final type = (contentType ?? '').split(';').first.trim();
  final head = statusCode == 200
      ? 'the site answered 200 with a page the app could not read'
      : 'HTTP $statusCode';
  final preview = body.trim().replaceAll(RegExp(r'\s+'), ' ');
  final shown = preview.isEmpty
      ? ' (empty reply)'
      : ' · ${preview.length > 120 ? preview.substring(0, 120) : preview}';
  return type.isEmpty ? '$head$shown' : '$head · $type$shown';
}

/// The body of a response, always as a map. A body that is not JSON is reported rather than
/// thrown, so a caller like the upload row can say what came back instead of "upload failed".
dynamic decodeAPIResponse(http.Response response) {
  try {
    return jsonDecode(response.body);
  } catch (_) {
    final said = nonJsonAnswer(
        response.statusCode, response.headers['content-type'], response.body);
    logger.w('Not JSON ➜ $said');
    return <String, dynamic>{
      'status': 'error',
      'message': said,
      'raw': response.body.length > 400 ? response.body.substring(0, 400) : response.body,
    };
  }
}

/// A multipart upload that reports the bytes it has handed to the connection, and that can be
/// aborted while it is still sending. package:http aborts through [http.Abortable], which is why
/// this mixes it in rather than building the body by hand.
class _ProgressMultipartRequest extends http.MultipartRequest with http.Abortable {
  _ProgressMultipartRequest(super.method, super.url,
      {this.abortTrigger, this.onProgress});

  @override
  final Future<void>? abortTrigger;

  final void Function(int sent, int total)? onProgress;

  @override
  http.ByteStream finalize() {
    final stream = super.finalize();
    final report = onProgress;
    if (report == null) return stream;
    final total = contentLength;
    var sent = 0;
    return http.ByteStream(
      stream.transform<List<int>>(
        StreamTransformer<List<int>, List<int>>.fromHandlers(
          handleData: (List<int> data, EventSink<List<int>> sink) {
            sent += data.length;
            report(sent, total);
            sink.add(data);
          },
        ),
      ),
    );
  }
}

/// The site adds a resized copy next to its own image fields as `<key>_thumb` (avatars 200 px,
/// photos and covers 1080 px, thumbnails 480 px). Where one is present and non-empty it replaces
/// the field for display; the full-size address stays under `<key>_full`. Nothing is added or
/// replaced when the site sends no `_thumb` (videos, remote images, older answers).
const _thumbKeys = {
  'user_picture', 'page_picture', 'group_picture', 'event_picture', 'picture',
  'source', 'photo', 'src', 'cover', 'user_cover', 'event_cover', 'thumbnail',
};

/// resized address -> original address, filled by [useThumbs], so a viewer can open the original.
final Map<String, String> thumbToFull = {};

/// The original image for a resized address; the address itself when it was never resized.
String fullImageUrl(String url) => thumbToFull[url] ?? url;

/// An image address the loader can actually fetch.
///
/// The site answers some fields with a full URL and others with a bare path
/// ("content/uploads/covers/x.jpg"). A bare path has no host, so the loader fails on it and
/// the picture simply never appears, and a viewer handed that address opens on nothing.
/// Resolving against the site first removes that class. Anything that is not http(s) comes
/// back empty rather than being handed on.
String absoluteImageUrl(String raw) {
  final v = raw.trim();
  if (v.isEmpty) return '';
  final parsed = Uri.tryParse(v);
  if (parsed == null) return '';
  if (parsed.hasScheme) {
    return (parsed.scheme == 'http' || parsed.scheme == 'https') ? parsed.toString() : '';
  }
  final base = Uri.parse(config.apiURL);
  final resolved = v.startsWith('/') ? base.resolve(v) : base.resolve('/$v');
  return resolved.toString();
}

/// A playable address for a file the site stored itself.
///
/// The site answers a story's track with a path relative to its own uploads folder
/// ("sounds/2026/12/x.mp3"), not a URL. Handed to the player unchanged it has no host and
/// nothing plays, which is the same class of breakage the video and image resolvers above
/// exist to stop. Resolving against the uploads folder first removes it.
String absoluteUploadUrl(String raw) {
  final v = raw.trim();
  if (v.isEmpty) return '';
  final parsed = Uri.tryParse(v);
  if (parsed == null) return '';
  if (parsed.hasScheme) {
    return (parsed.scheme == 'http' || parsed.scheme == 'https') ? parsed.toString() : '';
  }
  var path = v.startsWith('/') ? v.substring(1) : v;
  const uploads = 'content/uploads/';
  if (!path.startsWith(uploads)) path = '$uploads$path';
  return '${config.apiURL}/$path';
}

/// The address to hand to an image widget or a viewer: the original for a resized one,
/// resolved against the site when the site gave a bare path.
String imageToOpen(String raw) => absoluteImageUrl(fullImageUrl(raw));

/// A playable video URI from a payload value, or null when the value cannot be played.
///
/// The site can hand back a path ("content/uploads/videos/x.mp4") as well as a full URL. A relative
/// value reaches the player as a URI with no host, initialize() throws, and every video on that
/// surface fails at once, which is exactly the shape of "all videos are broken". Resolving against
/// the site first removes that class. Anything that is not http(s) is refused instead of handed on.
Uri? videoUri(String? raw) {
  final v = (raw ?? '').trim();
  if (v.isEmpty) return null;
  final parsed = Uri.tryParse(v);
  if (parsed == null) return null;
  Uri resolved;
  if (parsed.hasScheme) {
    resolved = parsed;
  } else {
    final base = Uri.parse(config.apiURL);
    resolved = v.startsWith('/') ? base.resolve(v) : base.resolve('/$v');
  }
  if (resolved.scheme != 'http' && resolved.scheme != 'https') return null;
  if (resolved.host.isEmpty) return null;
  return resolved;
}


void useThumbs(dynamic node) {
  if (node is List) {
    for (final e in node) {
      useThumbs(e);
    }
  } else if (node is Map) {
    for (final k in _thumbKeys) {
      final t = node['${k}_thumb'];
      if (t is String && t.isNotEmpty && node[k] is String && (node[k] as String).isNotEmpty) {
        node['${k}_full'] = node[k];
        thumbToFull[t] = node[k] as String;
        node[k] = t;
      }
    }
    for (final v in node.values.toList()) {
      if (v is Map || v is List) useThumbs(v);
    }
  }
}

// getGUID
String getGUID() {
  return Uuid().v4();
}

// convertedTime
DateTime convertedTime(String utcString) {
  final parts = utcString.split(' ');
  final date = parts[0].split('-').map(int.parse).toList();
  final time = parts[1].split(':').map(int.parse).toList();
  return DateTime.utc(date[0], date[1], date[2], time[0], time[1], time[2]).toLocal();
}

// isTrue
bool isTrue(dynamic value) {
  final valueType = value.runtimeType;
  if (valueType == String) {
    return value == '1' || value == 'true';
  } else if (valueType == bool) {
    return value;
  } else if (valueType == int) {
    return value == 1;
  }
  return false;
}

/// A post the server accepted but has not finished preparing (video still converting, or any
/// other deferred job). The site publishes it right away and flips `processing` off when it is
/// ready; until then the post is only shown to its author, labelled as processing.
bool isProcessingPost(Map post) =>
    isTrue(post['processing']) || isTrue(post['post_processing']) || isTrue(post['is_processing']);

// getSharedPref
Future<String?> getSharedPref(String name) async {
  SharedPreferences prefs = await SharedPreferences.getInstance();
  return prefs.getString(name);
}

// setSharedPref
Future<bool> setSharedPref(String name, String value) async {
  SharedPreferences prefs = await SharedPreferences.getInstance();
  return prefs.setString(name, value);
}

// removeSharedPref
Future<bool> removeSharedPref(String name) async {
  SharedPreferences prefs = await SharedPreferences.getInstance();
  return prefs.remove(name);
}

// getDeviceInfo
Future<Map<String, dynamic>> getDeviceInfo() async {
  final deviceInfoPlugin = DeviceInfoPlugin();
  final deviceInfo = await deviceInfoPlugin.deviceInfo;
  final allInfo = deviceInfo.data;
  return allInfo;
}


// requestMicPermission
Future<bool> requestMicPermission() async {
  var status = await Permission.microphone.status;
  if (!status.isGranted) {
    status = await Permission.microphone.request();
  }
  return status.isGranted;
}

// saveImageToGallery
Future<bool> saveImageToGallery(String imageURL) async {
  PermissionStatus status;
  if (Platform.isAndroid) {
    final androidInfo = await DeviceInfoPlugin().androidInfo;
    final sdkInt = androidInfo.version.sdkInt;
    if (sdkInt >= 33) {
      status = await Permission.photos.request();
    } else {
      status = await Permission.storage.request();
    }
    if (!status.isGranted) {
      return false;
    }
  } else {
    status = await Permission.storage.request();
    if (!status.isGranted) {
      return false;
    }
  }
  try {
    final response = await http.get(Uri.parse(imageURL));
    if (response.statusCode == 200) {
      final imageSaver = ImageGallerySaver();
      final Uint8List bytes = response.bodyBytes;
      await imageSaver.saveImage(bytes);
      return true;
    }
    return false;
  } catch (e) {
    return false;
  }
}

// showMessageOverlay
void showMessageOverlay(BuildContext context, String message) {
  final overlay = Overlay.of(context);
  late OverlayEntry entry;
  entry = OverlayEntry(
    builder: (_) => Center(
      child: Material(
        color: Colors.transparent,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.75),
            borderRadius: BorderRadius.circular(18),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.check, color: Colors.white, size: 30),
              SizedBox(height: 8),
              Text(message, style: TextStyle(color: Colors.white, fontSize: 16)),
            ],
          ),
        ),
      ),
    ),
  );
  overlay.insert(entry);
  Future.delayed(const Duration(seconds: 2), () {
    entry.remove();
  });
}

// parsedChatMessage
Widget parsedChatMessage(BuildContext context, String message, bool isCurrentUser, int fontSize) {
  final isHtml = RegExp(r'<(a|img)[^>]*>', caseSensitive: false).hasMatch(message);
  final textColor = isCurrentUser
      ? Colors.white
      : Theme.of(context).brightness == Brightness.dark
      ? Colors.white
      : Colors.black;

  if (isHtml) {
    return Html(
      shrinkWrap: true,
      data: message,
      style: {
        "body": Style(
          color: textColor,
          fontSize: FontSize(fontSize.toDouble()),
          margin: Margins.zero,
          textDecorationColor: textColor,
        ),
        "a": Style(
          textDecoration: TextDecoration.underline,
          color: textColor,
          fontSize: FontSize(fontSize.toDouble()),
        ),
      },
      onLinkTap: (url, attributes, element) {
        /* the site's own pages open on the app's screens, somebody else's in the browser after
           saying so, and anything else says what it cannot do */
        if (url != null) openAnyLink(context, url);
      },
    );
  } else {
    return Text(
      message,
      style: TextStyle(
        color: textColor,
        fontSize: fontSize.toDouble(),
      ),
    );
  }
}

// showImageUploadOptions
Future<String?> showImageUploadOptions({
  required BuildContext context,
  String handle = 'x-image',
  bool multiple = false,
  required Function(bool) setUploadingState,
}) async {
  final ImageSource? source = await showModalBottomSheet<ImageSource>(
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(15)),
    ),
    context: context,
    builder: (context) {
      return SafeArea(
        child: Container(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                onTap: () => Navigator.pop(context, ImageSource.camera),
                leading: const Icon(Icons.camera_alt_rounded),
                title: Text(tr('Camera')),
              ),
              ListTile(
                onTap: () => Navigator.pop(context, ImageSource.gallery),
                leading: const Icon(Icons.photo_library_rounded),
                title: Text(tr('Gallery')),
              ),
            ],
          ),
        ),
      );
    },
  );
  if (source != null) {
    final XFile? file = await ImagePicker().pickImage(source: source);
    if (file != null) {
      return await uploadImage(
        context: context,
        file: file,
        handle: handle,
        multiple: multiple,
        setUploadingState: setUploadingState,
      );
    }
  }
  return null;
}

// uploadImage
Future<String?> uploadImage({
  required BuildContext context,
  required XFile file,
  String? handle,
  bool? multiple,
  required Function(bool) setUploadingState,
}) async {
  try {
    setUploadingState(true);
    /* shrink before it leaves the phone, and only when that actually wins: the compressed file is
       uploaded only if it is smaller than the original, so an already-tight photo is untouched */
    final original = File(file.path);
    var uploadPath = file.path;
    var uploadName = file.name;
    try {
      final size = await original.length();
      if (shouldTryImageCompression(bytes: size, path: file.path)) {
        final target = imageTargetFor(handle);
        final candidate = await compressForUpload(original, target);
        if (candidate != null) {
          final candidateSize = await candidate.length();
          final chosen = pickUploadFile(
            original: original,
            originalBytes: size,
            candidate: candidate,
            candidateBytes: candidateSize,
          );
          if (!identical(chosen, original)) {
            uploadPath = chosen.path;
            uploadName = file.name.replaceAll(RegExp(r'\.[^.]+$'), '');
            uploadName = '$uploadName.${chosen.path.split('.').last}';
          }
        }
      }
    } catch (_) {
      /* compression is an optimisation: if anything about it fails, the original goes up */
    }
    final response = await sendAPIRequest(
      'data/upload',
      method: 'UPLOAD',
      rawBody: true,
      body: <String, String>{
        'type': 'photos',
        'handle': handle!,
        'multiple': multiple!.toString(),
        'name': uploadName,
        'guid': getGUID(),
      },
      files: [uploadPath],
    );
    final stored = uploadSourceOf(response);
    if (response['statusCode'] == 200 && stored != null) {
      setUploadingState(false);
      return stored;
    } else {
      setUploadingState(false);
      ScaffoldMessenger.of(context)
        ..removeCurrentSnackBar()
        ..showSnackBar(
          snackBarError(response['body']['message']),
        );
    }
  } catch (e) {
    setUploadingState(false);
    ScaffoldMessenger.of(context)
      ..removeCurrentSnackBar()
      ..showSnackBar(
        snackBarError(tr('There is something that went wrong!')),
      );
  }
  return null;
}

/// The stored source in a `data/upload` answer, whichever shape it arrives in.
///
/// The site answers with the path as **plain text** (`photos/2026/12/alsrori_<hash>.jpg`); some
/// answers wrap it in `{"data": "..."}`. Both mean the file is on the site. Reading only the second
/// shape is what made a working upload report "upload failed" — so every upload path in the app
/// reads its answer through this one function.
String? uploadSourceOf(Map answer) {
  final body = answer['body'];
  if (body is String) {
    final said = body.trim();
    if (said.isEmpty) return null;
    if (said.startsWith('{')) {
      try {
        final map = jsonDecode(said);
        return map is Map ? uploadSourceOf({'body': map}) : null;
      } catch (_) {
        return null;
      }
    }
    return said;
  }
  if (body is Map) {
    final data = body['data'];
    if (data is String) {
      final said = data.trim();
      return said.isEmpty ? null : said;
    }
    if (data is Map) {
      final src = '${data['src'] ?? data['source'] ?? ''}'.trim();
      return src.isEmpty ? null : src;
    }
  }
  return null;
}

/// Uploads one picture through the site's own upload route and returns the stored path.
///
/// This is the route the site's server measured working (`data/upload`, 200): it wants five fields
/// - `type`, `handle`, `multiple`, `guid`, `name` - plus the file, and it answers with the path as
/// **plain text** (`photos/2026/12/alsrori_<hash>.jpg`). A JSON answer is read too, so a change of
/// shape on the site does not silently break it. The direct-upload route (mint -> PUT -> confirm)
/// only accepts `video` and `reel`, so a picture must not go through it.
Future<String?> uploadPhotoSource({
  required File file,
  String handle = 'story',
  String? name,
  bool multiple = false,
  void Function(String note)? onNote,
  Duration timeout = const Duration(minutes: 3),
  /// The call itself, replaceable so a test can see the fields and the answer without a phone.
  Future<Map<String, dynamic>> Function(
          String endpoint,
          Map<String, String> body,
          List<String> files,
          bool rawBody,
          Duration timeout)? send,
}) async {
  try {
    final said = name ?? (file.uri.pathSegments.isEmpty ? 'photo.jpg' : file.uri.pathSegments.last);
    final fields = <String, String>{
      'type': 'photos',
      'handle': handle,
      'multiple': '$multiple',
      'name': said,
      'guid': getGUID(),
    };
    final answer = send == null
        ? await sendAPIRequest(
            'data/upload',
            method: 'UPLOAD',
            rawBody: true,
            timeout: timeout,
            body: fields,
            files: [file.path],
          )
        : await send('data/upload', fields, [file.path], true, timeout);
    final code = answer['statusCode'];
    final body = '${answer['body'] ?? ''}'.trim();
    onNote?.call('data/upload $code: ${body.length > 140 ? '${body.substring(0, 140)}…' : body}');
    if (code != 200 || body.isEmpty) return null;
    if (body.startsWith('{')) {
      final map = jsonDecode(body);
      final data = map is Map ? map['data'] : null;
      /* the site answers the stored path as a plain string under `data`
         ("photos/2026/12/alsrori_….png"), which this read only accepted as a map: a successful
         upload was thrown away, the story then tried a route that refuses pictures, and the share
         sat on its spinner. A string is the normal answer and is taken as the source. */
      final src = data is Map
          ? '${data['src'] ?? data['source'] ?? data['file'] ?? ''}'.trim()
          : (data is String
              ? data.trim()
              : (map is Map
                  ? '${map['src'] ?? map['source'] ?? map['message'] ?? ''}'.trim()
                  : ''));
      return src.isEmpty ? null : src;
    }
    return body;
  } catch (e) {
    onNote?.call('data/upload failed: $e');
    return null;
  }
}

// showVideoUploadOptions
Future<Map<String, dynamic>?> showVideoUploadOptions({
  required BuildContext context,
  String handle = 'x-video',
  bool multiple = false,
  required Function(bool) setUploadingState,
}) async {
  final ImageSource? source = await showModalBottomSheet<ImageSource>(
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(15)),
    ),
    context: context,
    builder: (context) {
      return SafeArea(
        child: Container(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                onTap: () => Navigator.pop(context, ImageSource.camera),
                leading: const Icon(Icons.camera_alt_rounded),
                title: Text(tr('Record')),
              ),
              ListTile(
                onTap: () => Navigator.pop(context, ImageSource.gallery),
                leading: const Icon(Icons.photo_library_rounded),
                title: Text(tr('Gallery')),
              ),
            ],
          ),
        ),
      );
    },
  );
  if (source != null) {
    final XFile? file = await ImagePicker().pickVideo(source: source);
    if (file != null) {
      var videoThumbnail = await VideoThumbnail.thumbnailData(
        video: file.path,
        imageFormat: ImageFormat.JPEG,
        maxWidth: 128,
        quality: 25,
      );
      var videoUrl = await uploadVideo(
        context: context,
        file: file,
        handle: handle,
        multiple: multiple,
        setUploadingState: setUploadingState,
      );
      return {
        'videoUrl': videoUrl,
        'videoThumbnail': videoThumbnail,
      };
    }
  }
  return null;
}

/// Which route's answer a video upload keeps: the presigned direct route when it produced a
/// stored source, the chunked route otherwise. Extracted so the choice itself is tested, since the
/// two routes need a network and a signed mint to run for real.
Future<String?> uploadVideoSource({
  required File file,
  required Future<String?> Function() direct,
  required Future<String> Function() chunked,
}) async {
  final fast = await direct();
  if (fast != null && fast.isNotEmpty) return fast;
  return chunked();
}

// uploadVideo
/// Uploads a video the way the composer does: the presigned direct route first, then the chunked
/// route in 2 MB pieces when the site refuses the fast one.
///
/// The old body sent the whole file in one multipart request with no timeout, so a 15 MB video on
/// a mobile network either hit the site's post limit or hung with no way out. Both routes below
/// carry their own timeouts, and the chunked one retries a piece instead of losing the file.
Future<String?> uploadVideo({
  required BuildContext context,
  required XFile file,
  String? handle,
  bool? multiple,
  required Function(bool) setUploadingState,
}) async {
  try {
    setUploadingState(true);
    final f = File(file.path);
    final src = await uploadVideoSource(
      file: f,
      direct: () => uploadDirect(file: f, kind: 'video', name: file.name),
      chunked: () => uploadChunked(
        file: f,
        type: 'video',
        send: (body, path) => sendAPIRequest('data/upload', method: 'UPLOAD', body: body, files: [path]),
      ),
    );
    setUploadingState(false);
    return src;
  } on UploadTooLarge catch (e) {
    /* the site's own ceiling: say the real number and ask for a smaller file, instead of sending
       the whole thing the slow way to be refused at the end */
    setUploadingState(false);
    ScaffoldMessenger.of(context)
      ..removeCurrentSnackBar()
      ..showSnackBar(snackBarError(tr(
              'Video is too large for this site (limit %s MB). Choose a smaller file.')
          .replaceFirst('%s', '${e.capMb}')));
  } on String catch (m) {
    setUploadingState(false);
    ScaffoldMessenger.of(context)
      ..removeCurrentSnackBar()
      ..showSnackBar(snackBarError(m == 'upload failed' || m == 'empty file' ? tr('Video upload failed') : m));
  } catch (e) {
    setUploadingState(false);
    ScaffoldMessenger.of(context)
      ..removeCurrentSnackBar()
      ..showSnackBar(snackBarError(describeUploadError(e)));
  }
  return null;
}

/// Maps the site's gender names to the app's own language.
/// "female" contains "male", so female is tested first.
String genderLabel(dynamic raw) {
  final name = (raw ?? '').toString().trim();
  if (name.isEmpty) return name;
  final l = name.toLowerCase();
  if (l.contains('female') || name.contains('أنثى') || name.contains('انثى')) {
    return tr('Female');
  }
  if (l.contains('male') || name.contains('ذكر')) {
    return tr('Male');
  }
  return name;
}

/// The backdrop a picture gets when the site's file will not load: a flat panel of the room's own
/// dark, never an empty box and never a black rectangle with a play button on it.
Widget siteImageFallback({IconData icon = Icons.image_not_supported_outlined, double? size}) =>
    ColoredBox(
      color: const Color(0xFF20242C),
      child: Center(
          child: Icon(icon, color: Colors.white24, size: size ?? 22)),
    );
