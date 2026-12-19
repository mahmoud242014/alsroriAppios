/// The site's live room reporting: the calls that make a room findable.
///
/// Publishing into the Agora channel is only half of going live. The site knows a room exists when
/// its own client says so: `live?do=ready` once the app is publishing, `live?do=ping` with
/// `frames=1` while it publishes, and `live?do=end` when it stops. Without them the site read room
/// 278 as ready 0, no frames, no host and no viewers while the emulator was broadcasting into that
/// channel - a room that looks live to its host and does not exist to anyone else, which is worse
/// than a room that refuses to open.
///
/// Three details cost a day each if missed:
///
/// * these endpoints answer HTTP 200 even when they refuse, with `{"status":"error","message":...}`
///   in the body. The status field is the truth; the HTTP code is not.
/// * every write needs the session's CSRF nonce in `X-Alrlive-Nonce`, fetched once from
///   `live?do=nonce` and stable for the life of the session.
/// * the sweep treats a room as dead when `last_seen` is over 300 seconds old, and once ready also
///   when `last_frame` is. The web studio pings every 60 seconds; this does the same.
library;

import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../common/config.dart' show apiURL;
import 'functions.dart';

/// One answer from the site's live endpoints, with the body already decoded.
class LiveSiteAnswer {
  const LiveSiteAnswer(this.statusCode, this.body);

  final int statusCode;
  final Map<String, dynamic> body;

  /// The site's own verdict. A 200 with `status: error` is a refusal, and this is what a caller
  /// has to read.
  bool get ok => body['status'] == 'success';

  Map<String, dynamic> get data {
    final d = body['data'];
    return d is Map ? Map<String, dynamic>.from(d) : <String, dynamic>{};
  }

  String get message => body['message']?.toString() ?? '';
}

/// How a request reaches the site. A test replaces this and never touches the network.
Future<LiveSiteAnswer> Function(
  String path, {
  required String method,
  Map<String, String> form,
  Map<String, String> headers,
}) liveSiteSend = _httpSend;

Future<LiveSiteAnswer> _httpSend(
  String path, {
  required String method,
  Map<String, String> form = const <String, String>{},
  Map<String, String> headers = const <String, String>{},
}) async {
  final uri = Uri.parse('$apiURL/$path');
  final token = await getSharedPref('x-auth-token') ?? '';
  final base = <String, String>{
    'X-Requested-With': 'XMLHttpRequest',
    if (token.isNotEmpty) 'x-auth-token': token,
    ...headers,
  };
  final response = method == 'POST'
      ? await http.post(uri, headers: base, body: form)
      : await http.get(uri, headers: base);
  Map<String, dynamic> body;
  try {
    final decoded = jsonDecode(response.body);
    body = decoded is Map ? Map<String, dynamic>.from(decoded) : <String, dynamic>{};
  } catch (_) {
    body = <String, dynamic>{};
  }
  return LiveSiteAnswer(response.statusCode, body);
}

/// The session's nonce, fetched once and kept. Empty when the site would not give one, and a caller
/// with no nonce must not attempt a write.
String _nonce = '';

Future<String> liveNonce({bool refresh = false}) async {
  if (_nonce.isNotEmpty && !refresh) return _nonce;
  final answer = await liveSiteSend('live?do=nonce', method: 'GET');
  final n = answer.ok ? (answer.data['nonce']?.toString() ?? '') : '';
  if (n.isNotEmpty) _nonce = n;
  return n;
}

/// For tests: forget the cached nonce between cases.
void resetLiveNonceForTest() => _nonce = '';

/// What the site answers when a host starts a room: the channel to publish into and the token for
/// it. The app mints its own room instead of being handed one, which is how a real host goes live.
class LiveStart {
  const LiveStart({
    required this.postId,
    required this.channel,
    required this.uid,
    required this.token,
    required this.appId,
    required this.title,
    required this.ready,
    required this.reused,
  });

  final String postId;
  final String channel;
  final String uid;
  final String token;
  final String appId;
  final String title;
  final bool ready;
  final bool reused;

  bool get isUsable => postId.isNotEmpty && channel.isNotEmpty && appId.isNotEmpty && token.isNotEmpty;

  static LiveStart? from(LiveSiteAnswer answer) {
    if (!answer.ok) return null;
    final d = answer.data;
    final start = LiveStart(
      postId: d['post_id']?.toString() ?? '',
      channel: d['channel']?.toString() ?? '',
      uid: d['uid']?.toString() ?? '',
      token: d['token']?.toString() ?? '',
      appId: d['app_id']?.toString() ?? '',
      title: d['title']?.toString() ?? '',
      ready: d['ready'] == true || d['ready'] == 1,
      reused: d['reused'] == true || d['reused'] == 1,
    );
    return start.isUsable ? start : null;
  }
}

/// Starts a room as the signed-in host. The room is real from here: it exists on the site, and the
/// channel and token below are what the studio publishes into.
Future<LiveStart?> liveStart({required String title, bool closed = false}) async {
  final nonce = await liveNonce();
  final answer = await liveSiteSend(
    'live?do=start',
    method: 'POST',
    form: <String, String>{'title': title, 'privacy': closed ? 'closed' : 'open'},
    headers: <String, String>{if (nonce.isNotEmpty) 'X-Alrlive-Nonce': nonce},
  );
  return LiveStart.from(answer);
}

/// Tells the site the host is publishing. This is the call whose absence made a real publish
/// invisible: without it the room never becomes ready and never appears anywhere.
Future<bool> liveReady(String postId) async {
  final nonce = await liveNonce();
  if (nonce.isEmpty) return false;
  final answer = await liveSiteSend(
    'live?do=ready',
    method: 'POST',
    form: <String, String>{'post_id': postId},
    headers: <String, String>{'X-Alrlive-Nonce': nonce},
  );
  if (!answer.ok) return false;
  /* the site sends ready:true, and a success without the field is still a success */
  final flag = answer.data['ready'];
  return flag == null || flag == true || flag == 1;
}

/// Says "still here", and whether a picture is flowing. `frames` is what keeps `last_frame` moving,
/// which is what puts the room in the list and on the reels card.
Future<bool> livePing(String postId, {bool frames = true}) async {
  final nonce = await liveNonce();
  if (nonce.isEmpty) return false;
  final answer = await liveSiteSend(
    'live?do=ping',
    method: 'POST',
    form: <String, String>{'post_id': postId, if (frames) 'frames': '1'},
    headers: <String, String>{'X-Alrlive-Nonce': nonce},
  );
  return answer.ok;
}

/// Ends the room on the site. Called from the stop button and from dispose, because a host who
/// backs out of the screen has still stopped being live.
Future<bool> liveEnd(String postId) async {
  final nonce = await liveNonce();
  if (nonce.isEmpty) return false;
  final answer = await liveSiteSend(
    'live?do=end',
    method: 'POST',
    form: <String, String>{'post_id': postId},
    headers: <String, String>{'X-Alrlive-Nonce': nonce},
  );
  return answer.ok;
}

/// Keeps the site's room state honest for as long as the host is publishing.
///
/// Ready once, then a ping a minute, then end. Everything is best effort and nothing throws into
/// the studio: a room that cannot be announced is a room that will not be found, but it is not a
/// reason to take the host's camera away mid-broadcast. The failures are logged with the site's own
/// message so they can be read later.
class LiveReporter {
  LiveReporter({
    required this.postId,
    this.interval = const Duration(seconds: 60),
    this.onFailure,
  });

  final String postId;
  final Duration interval;
  final void Function(String what, String message)? onFailure;

  Timer? _timer;
  bool _ended = false;

  bool get isReporting => _timer != null;

  /// Ready, then the first ping, then a ping every [interval]. Safe to call once.
  Future<void> start() async {
    if (_timer != null || _ended) return;
    final ready = await liveReady(postId);
    if (!ready) onFailure?.call('ready', 'the site did not mark the room ready');
    await _ping();
    _timer = Timer.periodic(interval, (_) => _ping());
  }

  Future<void> _ping() async {
    if (_ended) return;
    final ok = await livePing(postId, frames: true);
    if (!ok) onFailure?.call('ping', 'the site did not accept the frame ping');
  }

  /// Stops the cadence without ending the room.
  void stop() {
    _timer?.cancel();
    _timer = null;
  }

  /// Stops the cadence and ends the room, once.
  Future<void> end() async {
    if (_ended) return;
    _ended = true;
    stop();
    final ok = await liveEnd(postId);
    if (!ok) onFailure?.call('end', 'the site did not confirm the room ended');
  }
}
