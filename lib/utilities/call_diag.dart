import 'functions.dart';

/// One line of the call's own story, sent to the site as it happens.
///
/// The phone never reached the site's log while the call looked connected: the web side wrote its
/// heartbeat and the app wrote nothing at all, so the call that carried no media left no trace. Every
/// step now goes out on the site's own route, in both directions, and in a release build.
///
/// Nothing here can fail a call: a line that cannot be sent is dropped, and the call carries on.
enum CallDiagEvent {
  received,
  answered,
  token,
  joinOk,
  joinFail,
  peers,
  leave;

  /// The name the site's route takes.
  String get wire => switch (this) {
        CallDiagEvent.received => 'received',
        CallDiagEvent.answered => 'answered',
        CallDiagEvent.token => 'token',
        CallDiagEvent.joinOk => 'join_ok',
        CallDiagEvent.joinFail => 'join_fail',
        CallDiagEvent.peers => 'peers',
        CallDiagEvent.leave => 'leave',
      };
}

/// Replaceable in tests: the path and the body that would have been sent.
Future<void> Function(String path, Map<String, dynamic> body) callDiagSend = _defaultSend;

Future<void> _defaultSend(String path, Map<String, dynamic> body) =>
    sendAPIRequest(path, method: 'POST', body: body);

/// The site keeps only these characters, so the phone sends only these: a reason with Arabic in it
/// would arrive empty, and an empty reason is the line that would have explained the failure.
String callDiagClean(Object? value, {int max = 160}) {
  final s = '${value ?? ''}'.replaceAll(RegExp(r'[^A-Za-z0-9._:\- ]'), ' ').trim();
  return s.length <= max ? s : s.substring(0, max);
}

/// Fire and forget. The future is deliberately not awaited by callers.
void callDiag(
  CallDiagEvent event, {
  String callId = '',
  String role = '',
  String room = '',
  String uid = '',
  int tokenLen = 0,
  String code = '',
  String reason = '',
  int peers = 0,
  String transport = 'agora',
  String app = 'alsrori',
  String ver = '',
}) {
  final body = <String, dynamic>{
    'ev': event.wire,
    if (callId.isNotEmpty) 'call_id': callDiagClean(callId, max: 40),
    if (role.isNotEmpty) 'role': callDiagClean(role, max: 20),
    if (room.isNotEmpty) 'room': callDiagClean(room, max: 64),
    if (uid.isNotEmpty) 'uid': callDiagClean(uid, max: 40),
    if (tokenLen > 0) 'token_len': '$tokenLen',
    if (code.isNotEmpty) 'code': callDiagClean(code, max: 40),
    if (reason.isNotEmpty) 'reason': callDiagClean(reason),
    if (peers > 0) 'peers': '$peers',
    'transport': transport,
    'app': callDiagClean(app, max: 40),
    if (ver.isNotEmpty) 'ver': callDiagClean(ver, max: 20),
  };
  /* the call must never wait on its own diary */
  callDiagSend('chat/calls/diag', body).catchError((Object _) {});
}
