import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/user_provider.dart';
import '../../screens/conversation/call_flow_screen.dart';
import '../../routes/router.dart';
import '../call_api.dart';
import '../../widgets/tab_navigator.dart' show MediaPageRoute;

/// True while an incoming call screen is open.
///
/// A call reaches the app twice: once on the socket, and once as a push when the phone was away.
/// Both paths read this flag, so the same call rings once instead of stacking two screens.
bool callRingOpen = false;

/// Whether a push is a ringing call rather than a message.
///
/// The site's own pushes carry a `type`; a call push names the call in `call_id`. A payload with a
/// call id and no kind at all is still a call, because nothing else the site sends carries one.
bool isCallPush(Map<String, dynamic> data) {
  final kind = '${data['type'] ?? data['kind'] ?? data['notification_type'] ?? ''}'.toLowerCase();
  if (kind == 'call' || kind == 'incoming_call' || kind == 'call_offer') return true;
  final callId = '${data['call_id'] ?? data['callId'] ?? ''}'.trim();
  return callId.isNotEmpty && kind.isEmpty;
}

/// Whether the push says the camera is on. Unknown counts as a video call: a picture that never
/// comes is visible, a black square over a voice call is not.
bool _video(Map<String, dynamic> data) {
  final type = '${data['call_type'] ?? data['type'] ?? ''}'.toLowerCase();
  if (type == 'audio' || type == 'voice') return false;
  return true;
}

/// Ring for a call that arrived as a push, on a phone whose socket was asleep.
///
/// Returns true when the push was a call and has been handled: the caller must not also draw a
/// banner or open a conversation over it. The person is never answered for - the screen waits for
/// his tap, exactly like the socket path.
Future<bool> ringFromPush(AppRouter router, Map<String, dynamic> data) =>
    ringCall(router.navigatorKey, data);

/// The same, given the navigator directly, so a test can ring without a router.
Future<bool> ringCall(GlobalKey<NavigatorState>? navigatorKey, Map<String, dynamic> data) async {
  if (!isCallPush(data)) return false;
  if (callRingOpen) return true;
  final callId = '${data['call_id'] ?? data['callId'] ?? ''}'.trim();
  final callerId = '${data['caller_id'] ?? data['from'] ?? data['from_uid'] ?? ''}'.trim();
  final context = navigatorKey?.currentContext;
  /* nothing on screen to push onto: the app is starting, and its own watcher rings for the call
     from the ringing rows once the shell is up */
  if (context == null) return true;

  var selfUid = '';
  try {
    selfUid = '${ProviderScope.containerOf(context, listen: false).read(userProvider)['user_id'] ?? ''}';
  } catch (_) {/* the offer still carries enough to ring */}

  CallTicket? ticket;
  try {
    final ringing = await ringingCalls(uidFallback: selfUid);
    if (callId.isEmpty) {
      /* the push named the call but not its id: the site's ringing row is the row being answered,
         so it is taken whole instead of ringing a call that cannot be answered */
      if (ringing.isNotEmpty) ticket = ringing.first;
    } else {
      for (final call in ringing) {
        if (call.callId == callId) {
          ticket = call;
          break;
        }
      }
    }
  } catch (_) {/* the ring matters more than the name on it */}
  ticket ??= CallTicket(
    callId: callId,
    isVideo: _video(data),
    room: '',
    token: '',
    appId: '',
    uid: selfUid,
    callerId: callerId,
    callerName: '${data['caller_name'] ?? data['callerName'] ?? ''}',
    callerPicture: '${data['caller_picture'] ?? data['callerPicture'] ?? ''}',
    toUserId: selfUid,
    createdTime: '',
  );
  if (!context.mounted || callRingOpen) return true;
  callRingOpen = true;
  /* not awaited: the push has been handled the moment the screen is up, and the caller must not be
     held until the call ends */
  unawaited(Navigator.of(context)
      .push(MediaPageRoute(builder: (_) => CallFlowScreen(
          peerName: ticket!.callerName,
          peerAvatar: ticket.callerPicture,
          video: ticket.isVideo,
          selfUid: selfUid,
          ticket: ticket,
          incoming: true,
        ),
      ))
      .whenComplete(() => callRingOpen = false));
  return true;
}
