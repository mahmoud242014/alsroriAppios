import 'dart:async';

import 'package:flutter/material.dart';

import '../../utilities/call_api.dart';
import '../../utilities/call_diag.dart';
import '../../utilities/chat_socket.dart' show chatPush;
import '../../utilities/push/call_push.dart' show callRingOpen;
import 'call_flow_screen.dart';
import '../../widgets/tab_navigator.dart' show MediaPageRoute;

/// Listens for calls while the app is open, so the other phone actually rings.
///
/// The ring itself arrives on the realtime socket: the server sends `call` with `action: offer` to
/// every socket of the person being called, carrying the caller's uid, the call id and the offer.
/// That is the path the site's own page uses, and it is the one that rings the moment the caller
/// taps call.
///
/// The poll of the ringing rows stays, but only as the fallback it is: a socket that dropped while
/// the phone was asleep comes back with a call already ringing, and the rows are the only record of
/// it. Nothing here answers for the person: the screen waits for his tap, and a decline is sent to
/// the site so the caller learns the call is over.
class IncomingCallWatcher extends StatefulWidget {
  final String selfUid;
  final Widget child;
  final Duration interval;

  const IncomingCallWatcher({
    super.key,
    required this.selfUid,
    required this.child,
    this.interval = const Duration(seconds: 2),
  });

  @override
  State<IncomingCallWatcher> createState() => _IncomingCallWatcherState();
}

class _IncomingCallWatcherState extends State<IncomingCallWatcher> with WidgetsBindingObserver {
  Timer? _timer;
  final Set<String> _seen = {};
  bool _showing = false;

  /// Detaches the socket listener. Held so a watcher that goes away stops ringing for calls.
  void Function()? _detachSocket;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _attachSocket();
    _timer = Timer.periodic(widget.interval, (_) {
      /* the socket is opened by the shell a moment after this watcher is built, so a first attempt
         that finds nothing is retried on the tick rather than left as a phone that never rings */
      _attachSocket();
      _check();
    });
    _check();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    /* a phone that was asleep or in another app comes back with a call already ringing: the timer
       may have been frozen while the app was away, so ask the site right now instead of waiting for
       the next tick */
    if (state == AppLifecycleState.resumed) _check();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _detachSocket?.call();
    _detachSocket = null;
    _timer?.cancel();
    super.dispose();
  }

  /// Take the ring off the socket the app already holds. One listener for the life of this watcher,
  /// so a reconnect does not stack a second one.
  void _attachSocket() {
    if (_detachSocket != null) return;
    final socket = chatPush?.socket;
    if (socket == null) return;
    _detachSocket = socket.on('call', _onCallEvent);
  }

  /// A `call` event. Only `offer` starts a ring: `answer` and `ice` belong to a call that is already
  /// on screen, and the screen's own engine reads those.
  void _onCallEvent(Map<String, dynamic> event) {
    if ('${event['action'] ?? ''}' != 'offer') return;
    final callId = '${event['callId'] ?? event['call_id'] ?? ''}';
    /* an offer that names no id still rings: the site's ringing row carries the id, and a ring
       that cannot be answered is what the person saw when answering failed */
    if (callId.isNotEmpty && _seen.contains(callId)) return;
    final from = '${event['from'] ?? event['from_uid'] ?? ''}';
    /* the offer does not say whether it is a video call; the site's row does, and that is read
       before the screen opens, so this is only the fallback */
    _ring(callId: callId, from: from, video: event['video'] == true);
  }

  /// Show the incoming screen for a call the socket just announced, with the site's row for the
  /// caller's name, picture and whether the camera is on. A row that cannot be read is not a reason
  /// to stay silent: the ring still rings, with what the offer itself carried.
  Future<void> _ring({required String callId, required String from, required bool video}) async {
    /* a push may have rung for the same call first: one screen, not two */
    if (_showing || callRingOpen || !mounted) return;
    _showing = true;
    callRingOpen = true;
    CallTicket? ticket;
    try {
      final ringing = await ringingCalls(uidFallback: widget.selfUid);
      if (callId.isEmpty) {
        /* the offer named no call id: the site's own ringing row is the row being answered */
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
    if (!mounted) {
      _showing = false;
      return;
    }
    final id = ticket?.callId ?? callId;
    if (id.isNotEmpty) _seen.add(id);
    ticket ??= CallTicket(
      callId: id,
      isVideo: video,
      room: '',
      token: '',
      appId: '',
      uid: widget.selfUid,
      callerId: from,
      callerName: '',
      callerPicture: '',
      toUserId: widget.selfUid,
      createdTime: '',
    );
    await Navigator.of(context).push(MediaPageRoute(builder: (_) => CallFlowScreen(
        peerName: ticket!.callerName,
        peerAvatar: ticket.callerPicture,
        video: ticket.isVideo,
        selfUid: widget.selfUid,
        ticket: ticket,
        incoming: true,
      ),
    ));
    callRingOpen = false;
    _showing = false;
  }

  Future<void> _check() async {
    if (_showing || !mounted || widget.selfUid.isEmpty) return;
    List<CallTicket> calls;
    try {
      calls = await ringingCalls(uidFallback: widget.selfUid);
    } catch (_) {
      return; /* an unreadable answer is not a call */
    }
    if (!mounted || calls.isEmpty) return;
    /* the phone saw a call: the first line of its story, written before anything else happens */
    callDiag(CallDiagEvent.received, callId: calls.first.callId, uid: widget.selfUid);
    final next = calls.firstWhere((c) => !_seen.contains(c.callId), orElse: () => calls.first);
    if (_seen.contains(next.callId)) return;
    _seen.add(next.callId);
    _showing = true;
    await Navigator.of(context).push(MediaPageRoute(builder: (_) => CallFlowScreen(
        peerName: next.callerName,
        peerAvatar: next.callerPicture,
        video: next.isVideo,
        selfUid: widget.selfUid,
        ticket: next,
        incoming: true,
      ),
    ));
    _showing = false;
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
