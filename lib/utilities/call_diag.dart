import 'dart:convert';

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
  conn,
  leave;

  /// The name the site's route takes.
  String get wire => switch (this) {
        CallDiagEvent.received => 'received',
        CallDiagEvent.answered => 'answered',
        CallDiagEvent.token => 'token',
        CallDiagEvent.joinOk => 'join_ok',
        CallDiagEvent.joinFail => 'join_fail',
        CallDiagEvent.peers => 'peers',
        CallDiagEvent.conn => 'conn',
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
  String appId = '',
  String ticketApp = '',
  String initApp = '',
  String channel = '',
  String conn = '',
  String keys = '',
  String code = '',
  String reason = '',
  int? peers,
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
    if (peers != null) 'peers': '$peers',
    /* the two app ids and the channel the SDK reports, in full: a project id that differs in one
       character joins the same room name in a different project and sees nobody, and the site keeps
       these fields so the two phones' lines can be compared without a shortened copy */
    if (appId.isNotEmpty) 'app_id': callDiagClean(appId, max: 64),
    if (ticketApp.isNotEmpty) 'ticket_app': callDiagClean(ticketApp, max: 64),
    if (initApp.isNotEmpty) 'init_app': callDiagClean(initApp, max: 64),
    if (channel.isNotEmpty) 'channel': callDiagClean(channel, max: 64),
    if (conn.isNotEmpty) 'conn': callDiagClean(conn, max: 40),
    if (keys.isNotEmpty) 'app_keys': callDiagClean(keys, max: 64),
    'transport': transport,
    'app': callDiagClean(app, max: 40),
    if (ver.isNotEmpty) 'ver': callDiagClean(ver, max: 20),
  };
  /* the call must never wait on its own diary */
  callDiagSend('chat/calls/diag', body).catchError((Object _) {});
}


/// The role written inside the token itself, or empty when it cannot be read.
///
/// This is the line that matters most: if the side that answers still holds an `attendee` token,
/// Agora will let it into the room and refuse to publish, and the call shows a face and no voice.
/// The role is looked for in the decoded token text rather than assumed from what we asked for.
String tokenRole(String token) {
  if (token.isEmpty) return '';
  final found = <String>[];
  for (final part in token.split('.')) {
    for (final candidate in _decodeCandidates(part)) {
      for (final role in const ['publisher', 'subscriber', 'attendee', 'audience', 'broadcaster']) {
        if (candidate.contains(role) && !found.contains(role)) found.add(role);
      }
    }
  }
  if (found.isEmpty) return '';
  /* publisher wins when both appear: a token that can publish is what the call needs */
  if (found.contains('publisher')) return 'publisher';
  if (found.contains('broadcaster')) return 'broadcaster';
  if (found.contains('subscriber')) return 'subscriber';
  if (found.contains('attendee')) return 'attendee';
  return found.first;
}

Iterable<String> _decodeCandidates(String part) sync* {
  final padded = part.padRight(part.length + (4 - part.length % 4) % 4, '=');
  try {
    yield utf8.decode(base64Url.decode(padded), allowMalformed: true);
  } catch (_) {
    /* not base64: the raw text is the only thing there is */
  }
  yield part;
}


/// The channel name written inside the token, or empty when it cannot be read.
///
/// A token minted for one channel and used on another is refused by Agora without an exception,
/// which is exactly how a call sat connected with nobody in it. The join compares this with the
/// room it was told to enter and refuses out loud when they differ.
String tokenChannel(String token) {
  if (token.isEmpty) return '';
  for (final part in token.split('.')) {
    for (final candidate in _decodeCandidates(part)) {
      final m = RegExp(r'"(?:channelName|channel_name|channel)"\s*:\s*"([^"]{1,64})"')
          .firstMatch(candidate);
      if (m != null) return m.group(1)!;
    }
  }
  return '';
}
