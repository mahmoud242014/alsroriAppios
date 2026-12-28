import 'dart:async';

import 'live_socket.dart';

/// Telling the site's realtime server that the room exists.
///
/// The SFU carries the picture, and the site's HTTP endpoints make the room ready and findable, but
/// the socket server keeps its own list of rooms in memory. A viewer's `live:join` is answered
/// `join_denied ... reason: ended` when that list has never heard of the room, which is what a real
/// host hit: publishing to the SFU, and nobody able to come in.
///
/// The op is the site's own `live:create` - the one its room script sends when a host opens a room -
/// and the answer to wait for is `live:created`. A socket that comes back after a drop sends it
/// again, because the list it registered in was lost with the connection.
const String kLiveCreateOp = 'live:create';
const String kLiveCreatedOp = 'live:created';

/// The reasons the server gives when it has no such room. Only these are answered by creating it
/// again; anything else is the server's verdict about this person and is left alone.
const Set<String> kUnknownRoomReasons = {'ended', 'unknown', 'not_found', 'no_room', 'missing', 'notfound'};

class LiveRoomAnnouncer {
  LiveRoomAnnouncer({
    LiveSocket? socket,
    this.timeout = const Duration(seconds: 8),
    this.retryAfter = const Duration(seconds: 3),
  }) : _socket = socket ?? LiveSocket();

  /// The socket this announcer owns. Exposed so a caller can reuse it or close it.
  final LiveSocket _socket;
  LiveSocket get socket => _socket;

  /// How long one create may take to be answered before it counts as unannounced.
  final Duration timeout;

  /// How long to wait before telling the server again, when it answered that it never had the room.
  final Duration retryAfter;

  String _roomId = '';
  String _title = '';
  String _privacy = 'open';
  bool _created = false;
  bool _closed = false;
  bool _retried = false;
  Timer? _retry;
  final _cancels = <void Function()>[];

  /// Whether the server has answered `live:created` for this room.
  bool get created => _created;

  /// Open the socket on [roomId] and tell the server the room exists.
  ///
  /// Returns true only when the server answered `live:created`. A false is not fatal: the caller
  /// goes live anyway and says so in the log, because a room that is live on the site and silent on
  /// the socket is still better than a host who cannot start.
  Future<bool> announce({
    required String roomId,
    required String title,
    String privacy = 'open',
  }) async {
    if (_closed || roomId.isEmpty) return false;
    _roomId = roomId;
    _title = title;
    _privacy = privacy;
    _listen();
    try {
      if (!_socket.isOpen) await _socket.connect(room: roomId);
    } catch (e) {
      /* the socket would not open: the caller reports it, and the room stays unannounced */
      return false;
    }
    return _sendAndWait();
  }

  Future<bool> _sendAndWait() {
    final done = Completer<bool>();
    void Function() onCreated;
    void Function() onDenied;
    onCreated = _socket.on(kLiveCreatedOp, (m) {
      _created = true;
      if (!done.isCompleted) done.complete(true);
    });
    onDenied = _socket.on('live:denied', (m) {
      final reason = '${m['reason'] ?? ''}'.toLowerCase();
      if (kUnknownRoomReasons.contains(reason) && !_retried) {
        /* the server lost the room, or never had it: tell it again once, after a breath */
        _retried = true;
        _retry?.cancel();
        _retry = Timer(retryAfter, () {
          if (!_closed) _send();
        });
        return;
      }
      if (!done.isCompleted) done.complete(false);
    });
    _send();
    return done.future.timeout(timeout, onTimeout: () => false).whenComplete(() {
      onCreated();
      onDenied();
    });
  }

  void _listen() {
    if (_cancels.isNotEmpty) return;
    /* the list lives in the server's memory: a reconnect is exactly when it is gone */
    _cancels.add(_socket.on('reconnected', (_) {
      if (_closed || _roomId.isEmpty) return;
      _created = false;
      _send();
    }));
  }

  void _send() {
    if (_closed || _roomId.isEmpty) return;
    _socket.send(kLiveCreateOp, {'title': _title, 'privacy': _privacy, 'roomId': _roomId});
  }

  /// End the room for everybody else, then close the socket. Called when the host stops.
  Future<void> end() async {
    if (_closed) return;
    if (_roomId.isNotEmpty && _socket.isOpen) {
      _socket.send('live:end', {'roomId': _roomId});
    }
    await close();
  }

  Future<void> close() async {
    _closed = true;
    _retry?.cancel();
    _retry = null;
    for (final cancel in _cancels) {
      cancel();
    }
    _cancels.clear();
    await _socket.close();
  }
}
