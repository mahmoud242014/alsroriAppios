import 'call_switch.dart';
import 'functions.dart';

/// Calls, from the site's own endpoints under /apis/php.
///
/// The site answers a call with the Agora room and a token for the caller, so the app never holds
/// the app certificate. [CallTicket.appId] comes from the same answer; when the site has not added
/// it yet the ticket is unusable and [CallTicket.isUsable] says so, which is better than hardcoding
/// an app id that belongs to the site's console.
///
/// Seams for tests: every request goes through [callGet] / [callPost], which a test can replace.
Future<Map<String, dynamic>> Function(String path, Map<String, String> query) callGet =
    (path, query) => sendAPIRequest(path, queryParameters: query);

Future<Map<String, dynamic>> Function(String path, Map<String, dynamic> body) callPost =
    (path, body) => sendAPIRequest(path, method: 'POST', body: body);

String _s(dynamic v) => v == null ? '' : v.toString();

/// The app ids the answer carried, in the order they are preferred. Empty values are dropped, so a
/// site that sends `app_id: null` next to a real `agora_app_id` still yields one id.
Map<String, String> _appIds(Map m) {
  final out = <String, String>{};
  for (final k in const ['app_id', 'appId', 'agora_app_id']) {
    final v = _s(m[k]);
    if (v.isNotEmpty) out[k] = v;
  }
  return out;
}
bool _b(dynamic v) => v == true || v == 1 || v == '1';

/// The site reads `call_id` with `(int)` and refuses anything below 1, so the id goes out as a
/// number whenever it is one. The site's own log is the reason: an answer whose id never arrived
/// was written down as `call_id=0`, which reads like a missing field. A number makes the next bad
/// id look like what it is, and the site accepts either shape.
dynamic _idBody(String callId) {
  final t = callId.trim();
  return int.tryParse(t) ?? t;
}

/// Whether this is an id the site will accept. An empty string, '0' and a non-number are all
/// refused by the site with `Call id is required`, so they are stopped before the request.
bool hasCallId(String callId) {
  final n = int.tryParse(callId.trim());
  return n != null && n > 0;
}

/// The site wraps every answer as {status, data, timestamp}; the app's helper hands back the body.
Map<String, dynamic> callData(Map<String, dynamic> response) {
  final body = response['body'];
  if (body is Map) {
    final data = body['data'];
    if (data is Map) return Map<String, dynamic>.from(data);
    return Map<String, dynamic>.from(body);
  }
  return <String, dynamic>{};
}

/// The site's own refusal, with its code and its wording, so a screen can show the site's message
/// instead of inventing one. `caller_busy` and the balance refusal both arrive this way.
class CallRefused implements Exception {
  final String code;
  final String message;
  const CallRefused(this.code, this.message);
  @override
  String toString() => 'CallRefused($code)';
}

/// One call as the site describes it: the room to join, the token for this side, and who is on the
/// other end.
class CallTicket {
  final String callId;
  final bool isVideo;
  final String room;
  final String token;
  final String appId;

  /// Every app id the answer carried, by the key it came under.
  ///
  /// The site may send one or more of `app_id`, `appId` and `agora_app_id`. Only one of them is
  /// used, so if two of them ever disagree the phone would join a different Agora project from the
  /// one the token was minted in and see nobody, with no error anywhere. Keeping all of them lets
  /// the call say which one it took and whether they matched.
  final Map<String, String> appIdSources;
  final String uid;
  final String callerId;
  final String callerName;
  final String callerPicture;
  final String toUserId;
  final String createdTime;

  const CallTicket({
    required this.callId,
    required this.isVideo,
    required this.room,
    required this.token,
    required this.appId,
    this.appIdSources = const {},
    required this.uid,
    required this.callerId,
    required this.callerName,
    required this.callerPicture,
    required this.toUserId,
    required this.createdTime,
  });

  /// True when the site gave us everything needed to actually join. A call row without an app id
  /// or a room can be rung but not connected, and the screens say so rather than failing silently.
  /// A copy with the video flag corrected. The answer endpoint can come back without `is_video`,
  /// and a video call that joins audio-only is black on both phones.
  /// A copy with fields replaced. The answer carries this side's room and token but not who is on
  /// the other end, so the ring's own ticket fills those in rather than being thrown away.
  CallTicket copyWith({
    bool? isVideo,
    String? room,
    String? token,
    String? appId,
    String? callerId,
    String? callerName,
    String? callerPicture,
    String? toUserId,
  }) =>
      CallTicket(
        callId: callId,
        isVideo: isVideo ?? this.isVideo,
        room: room ?? this.room,
        token: token ?? this.token,
        appId: appId ?? this.appId,
        appIdSources: appIdSources,
        uid: uid,
        callerId: callerId ?? this.callerId,
        callerName: callerName ?? this.callerName,
        callerPicture: callerPicture ?? this.callerPicture,
        toUserId: toUserId ?? this.toUserId,
        createdTime: createdTime,
      );

  /// Whether the site's answer is enough to start this call.
  ///
  /// On Agora the room, the token and the app id are the whole call: without them there is nowhere
  /// to join. On the site's own signalling they are Agora's fields and mean nothing, because the
  /// call is addressed by its id and by the person at the other end. [socketCallsEnabled] decides
  /// which of the two the app is doing, so a screen never refuses a call over a field the engine
  /// will not read. The Agora rule stays exactly as it was while the switch is off.
  /// The four fields a join needs on Agora. Without all of them the ticket is not a call.
  bool get hasJoinFields =>
      callId.isNotEmpty && room.isNotEmpty && token.isNotEmpty && appId.isNotEmpty && uid.isNotEmpty;

  bool get isUsable => socketCallsEnabled
      ? callId.isNotEmpty && (callerId.isNotEmpty || toUserId.isNotEmpty)
      : callId.isNotEmpty && room.isNotEmpty && token.isNotEmpty && appId.isNotEmpty;

  factory CallTicket.from(Map m, {String uidFallback = ''}) => CallTicket(
        callId: _s(m['call_id']),
        isVideo: _b(m['is_video']) || _s(m['type']) == 'video',
        room: _s(m['room']),
        token: _s(m['token']),
        /* the site adds appId additively; until it lands, accept it from either place. Every key
           that carried a value is kept, so a disagreement between them is visible on the panel. */
        appId: _appIds(m).values.isEmpty ? '' : _appIds(m).values.first,
        appIdSources: _appIds(m),
        uid: _s(m['uid']).isEmpty ? uidFallback : _s(m['uid']),
        callerId: _s(m['caller_id']),
        callerName: _s(m['caller_name']),
        callerPicture: _s(m['caller_picture']),
        toUserId: _s(m['to_user_id']),
        createdTime: _s(m['created_time']),
      );
}

CallTicket? _ticket(Map<String, dynamic> response, {String uidFallback = ''}) {
  final body = response['body'];
  final code = response['statusCode'];
  final st = body is Map ? _s(body['status']) : '';
  if (code == 200 && st == 'success') {
    final d = callData(response);
    final raw = d['call'] ?? d;
    if (raw is Map) {
      final t = CallTicket.from(Map<String, dynamic>.from(raw), uidFallback: uidFallback);
      if (t.callId.isNotEmpty) return t;
    }
    /* a 200 with no call row is the site saying why: `data.state` is `user_not_found` or
       `caller_busy`, and dropping it is what made every one of those read as a plain failure */
    final state = _s(d['state']).trim();
    if (state.isNotEmpty && state != 'ringing' && state != 'answered') {
      throw CallRefused(state, _s(d['message']));
    }
    return null;
  }
  final msg = body is Map ? _s(body['message']).isEmpty ? _s(body['error']) : _s(body['message']) : '';
  final refusal = body is Map ? _s(body['code']).isEmpty ? _s(body['state']) : _s(body['code']) : '';
  throw CallRefused(refusal.isEmpty ? '$code' : refusal, msg);
}

/// POST chat/calls/create {type, user_id}. Refuses with `caller_busy` when either side has a call
/// row inside the site's window, and with the site's own recharge wording when a paid call cannot
/// be covered by the caller's balance. Both arrive as [CallRefused].
Future<CallTicket?> createCall({
  required String userId,
  required bool video,
  String uidFallback = '',
}) async {
  final r = await callPost('chat/calls/create', {'type': video ? 'video' : 'audio', 'user_id': userId});
  return _ticket(r, uidFallback: uidFallback);
}

/// The id this side must answer with.
///
/// A ring can reach the phone without one: the push and the socket offer both carry the call, but
/// the site's ringing row is where the id really lives, and the lookup that was meant to fill it
/// in read a shape the site does not send (it answers one `call` object, not a `calls` list), so
/// the answer went out with an empty id and the site refused it, writing `call_id=0` in its log.
/// So: keep a real id, ask the site when the ring did not bring one, and refuse here rather than
/// posting a zero.
Future<String> resolveCallId(String callId, {String uidFallback = ''}) async {
  if (hasCallId(callId)) return callId.trim();
  try {
    final ringing = await ringingCalls(uidFallback: uidFallback);
    if (ringing.isNotEmpty) return ringing.first.callId;
  } catch (_) {/* the refusal below is the honest answer when the site cannot be read */}
  throw const CallRefused('call_id_missing', '');
}

/// POST chat/calls/answer {call_id}: the callee picks up, and gets their own room and token back.
Future<CallTicket?> answerCall(String callId, {String uidFallback = ''}) async {
  final id = await resolveCallId(callId, uidFallback: uidFallback);
  final r = await callPost('chat/calls/answer', {'call_id': _idBody(id)});
  return _ticket(r, uidFallback: uidFallback);
}

/// Declining happens while the row still rings, so the id can come from the ringing row when the
/// ring itself did not carry one.
Future<bool> declineCall(String callId) async {
  final id = await resolveCallId(callId);
  return _plain('chat/calls/decline', id);
}

Future<bool> endCall(String callId) => _plain('chat/calls/end', callId);

/// POST chat/calls/update {call_id}: the heartbeat that keeps the row alive while the call runs.
Future<bool> callHeartbeat(String callId) => _plain('chat/calls/update', callId);

Future<bool> _plain(String path, String callId) async {
  if (!hasCallId(callId)) throw const CallRefused('call_id_missing', '');
  final r = await callPost(path, {'call_id': _idBody(callId)});
  final body = r['body'];
  final st = body is Map ? _s(body['status']) : '';
  if (r['statusCode'] == 200 && st == 'success') return true;
  if (r['statusCode'] == 200) return true; /* a bare 200 with no envelope still means done */
  final msg = body is Map ? _s(body['message']).isEmpty ? _s(body['error']) : _s(body['message']) : '';
  final refusal = body is Map ? _s(body['code']).isEmpty ? _s(body['state']) : _s(body['code']) : '';
  throw CallRefused(refusal.isEmpty ? '${r['statusCode']}' : refusal, msg);
}

/// GET chat/calls/ringing: the calls waiting for this user, newest first. A callee polls this.
Future<List<CallTicket>> ringingCalls({String uidFallback = ''}) async {
  final r = await callGet('chat/calls/ringing', const {});
  if (r['statusCode'] != 200) {
    final body = r['body'];
    final msg = body is Map ? _s(body['message']) : '';
    throw CallRefused('${r['statusCode']}', msg);
  }
  final d = callData(r);
  final raw = d['calls'] ?? d['call'] ?? (r['body'] is Map ? (r['body'] as Map)['calls'] : null);
  /* the site answers ONE call object with a `ringing` flag, `{"ringing":true,"call":{...}}`, not a
     list. Reading only a list is what left the callee with no row to answer, and the empty answer
     is what the site wrote down as call_id=0. Both shapes are read here. */
  final entries = raw is List ? raw : (raw is Map ? <dynamic>[raw] : const <dynamic>[]);
  final out = <CallTicket>[];
  for (final e in entries) {
    if (e is Map) {
      final t = CallTicket.from(Map<String, dynamic>.from(e), uidFallback: uidFallback);
      if (t.callId.isNotEmpty) out.add(t);
    }
  }
  return out;
}

/// What the caller learns from polling: the site's own state word, and the ticket when it exists.
class CallStatus {
  final String state; // ringing | answered | declined | ended | missed
  final CallTicket? call;

  /// The site's own `answered` flag, when the answer carries one.
  ///
  /// The row in `conversations_calls` said `answered=1, duration=31` while the caller's screen sat
  /// on «connecting»: the screen only read the `state` word, and an answer that says `answered: 1`
  /// without that word left the caller waiting through a call that had already happened.
  final bool answeredFlag;
  const CallStatus(this.state, this.call, {this.answeredFlag = false});

  bool get isAnswered => state == 'answered' || answeredFlag;
  bool get isOver => const ['declined', 'ended', 'missed', 'canceled'].contains(state);
}

/// GET chat/calls/status?call_id=: the caller polls this to learn whether the other side answered.
Future<CallStatus> callStatus(String callId, {String uidFallback = ''}) async {
  if (!hasCallId(callId)) throw const CallRefused('call_id_missing', '');
  final r = await callGet('chat/calls/status', {'call_id': _idBody(callId).toString()});
  if (r['statusCode'] != 200) {
    final body = r['body'];
    final msg = body is Map ? _s(body['message']) : '';
    throw CallRefused('${r['statusCode']}', msg);
  }
  final d = callData(r);
  final state = _s(d['state'] ?? (r['body'] is Map ? (r['body'] as Map)['state'] : ''));
  final raw = d['call'];
  CallTicket? t;
  if (raw is Map) {
    final built = CallTicket.from(Map<String, dynamic>.from(raw), uidFallback: uidFallback);
    if (built.callId.isNotEmpty) t = built;
  }
  /* the flag can arrive beside the state, inside the ticket, or as the ticket's own number */
  final body = r['body'];
  bool flag = false;
  Object? rawFlag = d['answered'];
  if (rawFlag == null && body is Map) rawFlag = body['answered'];
  if (rawFlag == null && raw is Map) rawFlag = raw['answered'];
  flag = rawFlag == true || rawFlag == 1 || '$rawFlag'.trim() == '1';
  return CallStatus(state, t, answeredFlag: flag);
}
