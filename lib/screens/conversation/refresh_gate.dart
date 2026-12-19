/// Event-driven "check for new messages now" requests (after a successful send,
/// on app resume). It never changes the steady poll interval. It
///  - skips a request while a refresh it started is still running,
///  - skips requests closer than [minGap] to the last accepted one (resume bursts),
///  - does nothing after [dispose],
///  - keeps working after the action throws (offline/error).
/// The recurring timer keeps calling the screen's own guarded poll; this gate only adds
/// bounded one-off requests on user/lifecycle events.
class ChatRefreshGate {
  ChatRefreshGate({
    required this.action,
    this.minGap = const Duration(seconds: 3),
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final Future<void> Function() action;
  final Duration minGap;
  final DateTime Function() _clock;
  bool _busy = false;
  bool _disposed = false;
  DateTime? _last;
  int accepted = 0;

  bool get busy => _busy;

  /// Returns true when a refresh was started.
  ///
  /// [minGap] overrides the default spacing for this one request. The realtime socket
  /// uses a zero gap: when the server says a message, a typing state or a read receipt
  /// changed, waiting three seconds to look is exactly the latency this is here to remove.
  /// Requests still never overlap.
  Future<bool> request({Duration? minGap}) async {
    if (_disposed || _busy) return false;
    final gap = minGap ?? this.minGap;
    final now = _clock();
    final last = _last;
    if (last != null && now.difference(last) < gap) return false;
    _last = now;
    _busy = true;
    accepted++;
    try {
      await action();
    } catch (_) {
      // The screen's poll handles and reports errors; a failed refresh must not wedge the gate.
    } finally {
      _busy = false;
    }
    return true;
  }

  void dispose() => _disposed = true;
}
