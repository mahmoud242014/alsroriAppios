import 'dart:async';

import 'live_socket.dart';

/// Chat over the realtime socket: the typing indicator, the read receipt and the
/// instant message, on the same connection the live room uses.
///
/// What this can and cannot do, read from the server and the site's own client:
/// - the server relays `message`, `typing`, `read` and `reaction` to everyone in a
///   conversation thread except the sender, and it refuses a thread the token was not
///   minted for (`cids`), so the site stays the authority on who may read what;
/// - a message that is *posted* still goes over HTTP, because the PHP side has no way to
///   push into the socket server (that server only serves `/health` and `/`; there is no
///   ingest path). So a client that wants its own sends delivered instantly has to send
///   the socket `message` itself after the post, and everyone else in the thread gets it
///   at once;
/// - a client that is not in the thread when the message is relayed - a phone that was
///   asleep, a browser tab that was closed - still needs the poll to catch up. That is
///   exactly why the site keeps its poll and only speeds it up while the socket is up.
///
/// So this is the accelerator, not a replacement for the thread poll, and the screens use
/// both: push for what it can carry, the poll as the backstop.

enum ChatPushKind { message, typing, read, reaction, presence, joined, other }

/// One event from the socket, already reduced to what a chat screen needs.
class ChatPushEvent {
  final ChatPushKind kind;
  final String conversationId;
  final String uid;
  final String mid;
  final String html;
  final bool typing;
  final int upto;
  final String reaction;

  const ChatPushEvent({
    required this.kind,
    this.conversationId = '',
    this.uid = '',
    this.mid = '',
    this.html = '',
    this.typing = false,
    this.upto = 0,
    this.reaction = '',
  });
}

/// The chat side of the socket, for the whole app: one connection, many threads.
class ChatSocket {
  ChatSocket({LiveSocket? socket, this.ownsSocket = true})
      : socket = socket ?? LiveSocket() {
    _wire();
  }

  final LiveSocket socket;
  final bool ownsSocket;

  final _events = StreamController<ChatPushEvent>.broadcast();
  final _cancels = <void Function()>[];
  final _joined = <String>{};

  /// The threads this side is currently joined to.
  Set<String> get joined => {..._joined};

  /// Push events for every joined thread.
  Stream<ChatPushEvent> get events => _events.stream;

  bool get isConnected => socket.isOpen;

  void _wire() {
    void on(String type, void Function(Map<String, dynamic> m) fn) {
      _cancels.add(socket.on(type, fn));
    }

    on('message', (m) => _emit(ChatPushEvent(
          kind: ChatPushKind.message,
          conversationId: _s(m['cid']),
          uid: _s(m['from']),
          mid: _s(m['mid']),
          html: _s(m['html']),
        )));

    on('typing', (m) => _emit(ChatPushEvent(
          kind: ChatPushKind.typing,
          conversationId: _s(m['cid']),
          uid: _s(m['uid']),
          typing: m['on'] == true,
        )));

    on('read', (m) => _emit(ChatPushEvent(
          kind: ChatPushKind.read,
          conversationId: _s(m['cid']),
          uid: _s(m['uid']),
          upto: _i(m['upto']),
        )));

    on('reaction', (m) => _emit(ChatPushEvent(
          kind: ChatPushKind.reaction,
          conversationId: _s(m['cid']),
          uid: _s(m['uid']),
          mid: _s(m['mid']),
          reaction: _s(m['reaction']),
        )));

    on('presence', (m) => _emit(ChatPushEvent(
          kind: ChatPushKind.presence,
          uid: _s(m['uid']),
          typing: m['online'] == true,
        )));

    /* after a reconnect the server has forgotten every thread this socket had joined,
       so each one is joined again. A thread the token no longer covers is refused with
       an error and simply stays on the poll. */
    on('reconnected', (_) {
      for (final cid in _joined) {
        socket.send('join', {'cid': cid});
      }
    });

    on('error', (m) {
      final cid = _s(m['cid']);
      if (cid.isNotEmpty) _joined.remove(cid);
    });
  }

  /// Connect the socket. Safe to call when it is already up.
  Future<void> open() async {
    if (socket.isOpen) return;
    await socket.connect();
  }

  /// Join a conversation thread. The server refuses a thread the token was not minted
  /// for, so this is safe to call for anything the site lists.
  void join(String conversationId) {
    if (conversationId.isEmpty) return;
    _joined.add(conversationId);
    if (!socket.isOpen) return;
    socket.send('join', {'cid': conversationId});
  }

  void leave(String conversationId) {
    if (conversationId.isEmpty) return;
    _joined.remove(conversationId);
    if (!socket.isOpen) return;
    socket.send('leave', {'cid': conversationId});
  }

  /// Tell the thread somebody is typing, or has stopped.
  void typing(String conversationId, {required bool on}) {
    if (!socket.isOpen || conversationId.isEmpty) return;
    socket.send('typing', {'cid': conversationId, 'on': on});
  }

  /// Tell the thread how far this side has read.
  void read(String conversationId, int upto) {
    if (!socket.isOpen || conversationId.isEmpty) return;
    socket.send('read', {'cid': conversationId, 'upto': upto});
  }

  /// Relay a message this side has just posted, so the other side draws it without
  /// waiting for its poll. [html] is what the site rendered for the message.
  void message(String conversationId, {required String html, String mid = ''}) {
    if (!socket.isOpen || conversationId.isEmpty || html.isEmpty) return;
    socket.send('message', {'cid': conversationId, 'html': html, 'mid': mid});
  }

  /// Relay a reaction that was just made over HTTP.
  void reaction(String conversationId, {required String mid, String reaction = ''}) {
    if (!socket.isOpen || conversationId.isEmpty || mid.isEmpty) return;
    socket.send('reaction', {'cid': conversationId, 'mid': mid, 'reaction': reaction});
  }

  void _emit(ChatPushEvent event) {
    if (event.conversationId.isNotEmpty && _joined.isNotEmpty && !_joined.contains(event.conversationId)) {
      return;
    }
    if (!_events.isClosed) _events.add(event);
  }

  Future<void> dispose() async {
    for (final cancel in _cancels) {
      cancel();
    }
    _cancels.clear();
    _joined.clear();
    await _events.close();
    if (ownsSocket) await socket.close();
  }
}

/// The app-wide chat socket, assigned once the user is signed in. Screens read it and
/// treat null as "no socket": everything keeps working on the poll, exactly as before.
ChatSocket? chatPush;

String _s(dynamic v) => v == null ? '' : v.toString();
int _i(dynamic v) => v is int ? v : int.tryParse('$v') ?? 0;
