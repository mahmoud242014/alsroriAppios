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
bool _b(dynamic v) => v == true || v == 1 || v == '1';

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
  CallTicket copyWith({bool? isVideo}) => CallTicket(
        callId: callId,
        isVideo: isVideo ?? this.isVideo,
        room: room,
        token: token,
        appId: appId,
        uid: uid,
        callerId: callerId,
        callerName: callerName,
        callerPicture: callerPicture,
        toUserId: toUserId,
        createdTime: createdTime,
      );

  /// Whether the site's answer is enough to start this call.
  ///
  /// On Agora the room, the token and the app id are the whole call: without them there is nowhere
  /// to join. On the site's own signalling they are Agora's fields and mean nothing, because the
  /// call is addressed by its id and by the person at the other end. [socketCallsEnabled] decides
  /// which of the two the app is doing, so a screen never refuses a call over a field the engine
  /// will not read. The Agora rule stays exactly as it was while the switch is off.
  bool get isUsable => socketCallsEnabled
      ? callId.isNotEmpty && (callerId.isNotEmpty || toUserId.isNotEmpty)
      : callId.isNotEmpty && room.isNotEmpty && token.isNotEmpty && appId.isNotEmpty;

  factory CallTicket.from(Map m, {String uidFallback = ''}) => CallTicket(
        callId: _s(m['call_id']),
        isVideo: _b(m['is_video']) || _s(m['type']) == 'video',
        room: _s(m['room']),
        token: _s(m['token']),
        /* the site adds appId additively; until it lands, accept it from either place */
        appId: _s(m['app_id'] ?? m['appId'] ?? m['agora_app_id']),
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

/// POST chat/calls/answer {call_id}: the callee picks up, and gets their own room and token back.
Future<CallTicket?> answerCall(String callId, {String uidFallback = ''}) async {
  final r = await callPost('chat/calls/answer', {'call_id': callId});
  return _ticket(r, uidFallback: uidFallback);
}

Future<bool> declineCall(String callId) => _plain('chat/calls/decline', callId);

Future<bool> endCall(String callId) => _plain('chat/calls/end', callId);

/// POST chat/calls/update {call_id}: the heartbeat that keeps the row alive while the call runs.
Future<bool> callHeartbeat(String callId) => _plain('chat/calls/update', callId);

Future<bool> _plain(String path, String callId) async {
  final r = await callPost(path, {'call_id': callId});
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
  final out = <CallTicket>[];
  for (final e in (raw is List ? raw : const [])) {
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
  const CallStatus(this.state, this.call);

  bool get isAnswered => state == 'answered';
  bool get isOver => const ['declined', 'ended', 'missed', 'canceled'].contains(state);
}

/// GET chat/calls/status?call_id=: the caller polls this to learn whether the other side answered.
Future<CallStatus> callStatus(String callId, {String uidFallback = ''}) async {
  final r = await callGet('chat/calls/status', {'call_id': callId});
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
  return CallStatus(state, t);
}
