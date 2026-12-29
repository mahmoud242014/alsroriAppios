import 'dart:async';

import 'package:flutter/material.dart';

import '../../utilities/call_api.dart';
import 'call_flow_screen.dart';

/// Listens for calls while the app is open, so the other phone actually rings.
///
/// The site keeps the ringing rows; this asks it every few seconds and shows the incoming screen for
/// a call it has not already shown. Nothing here answers for the person: the screen waits for his
/// tap, and a decline is sent to the site so the caller learns the call is over.
class IncomingCallWatcher extends StatefulWidget {
  final String selfUid;
  final Widget child;
  final Duration interval;

  const IncomingCallWatcher({
    super.key,
    required this.selfUid,
    required this.child,
    this.interval = const Duration(seconds: 4),
  });

  @override
  State<IncomingCallWatcher> createState() => _IncomingCallWatcherState();
}

class _IncomingCallWatcherState extends State<IncomingCallWatcher> with WidgetsBindingObserver {
  Timer? _timer;
  final Set<String> _seen = {};
  bool _showing = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _timer = Timer.periodic(widget.interval, (_) => _check());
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
    _timer?.cancel();
    super.dispose();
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
    final next = calls.firstWhere((c) => !_seen.contains(c.callId), orElse: () => calls.first);
    if (_seen.contains(next.callId)) return;
    _seen.add(next.callId);
    _showing = true;
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => CallFlowScreen(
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
