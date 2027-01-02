import 'dart:async';
import 'dart:convert';

import 'dart:io';

import 'package:flutter/widgets.dart' show AppLifecycleListener;

import '../common/config.dart' as config;
import 'functions.dart' show getSharedPref;

/// The realtime socket: one WebSocket to the site's own server, carrying live rooms,
/// call signalling and chat.
///
/// This file is the transport and nothing else. It knows how to mint a token, open the
/// socket, keep it alive, queue what was said before it opened, reconnect when it drops,
/// and hand every message to whoever is listening. It knows nothing about rooms, media
/// or screens; those are the callers' business.
///
/// The server's rules this has to respect, read from the running app.js:
/// - the upgrade is refused with HTTP 401 for a missing, expired or badly signed token;
/// - more than 8 sockets for one uid, or 200 in total, is refused with 503;
/// - the server sends a WebSocket ping every 25s and reaps a socket silent for 70s, and
///   something in front of it cuts an idle connection at about 350-400s, so this sends a
///   ping of its own every 25s;
/// - the first message from the server is always `hello` with the uid and a socket id.

/// A token from the site: the signed string, who it names, how long it lasts, and the URL.
class LiveToken {
  final String token;
  final String uid;
  final int expiresIn;
  final String url;
  const LiveToken({
    required this.token,
    this.uid = '',
    this.expiresIn = 3600,
    this.url = 'wss://live.alsrori.com/',
  });

  bool get isUsable => token.isNotEmpty && url.isNotEmpty;

  /// When this token stops being accepted, kept a little early so a reconnect never
  /// arrives with a token that expired on the way.
  DateTime get refreshAt =>
      DateTime.now().add(Duration(seconds: expiresIn > 300 ? expiresIn - 300 : expiresIn));
}

/// Where tokens come from. A test replaces this; the app uses [fetchRealtimeToken].
typedef LiveTokenFetcher = Future<LiveToken> Function({String? room});

/// The socket itself, behind an interface so the transport can be tested without a server.
abstract class LiveSocketTransport {
  Future<void> connect(Uri url);

  /// Every text frame, parsed. A frame that is not a JSON object is dropped here.
  Stream<Map<String, dynamic>> get messages;

  void send(String text);

  /// How often the platform should send its own WebSocket ping, or null for never.
  void setPingInterval(Duration? every);

  Future<void> close();
}

/// dart:io's WebSocket, which answers the server's pings by itself and can send its own.
class IoLiveSocketTransport implements LiveSocketTransport {
  WebSocket? _socket;
  final _out = StreamController<Map<String, dynamic>>.broadcast();

  /// Why the socket ended, as the platform reports it: `code reason`, or the error that arrived
  /// instead of a clean close. Empty while it is up.
  String closeInfo = '';

  @override
  Stream<Map<String, dynamic>> get messages => _out.stream;

  @override
  Future<void> connect(Uri url) async {
    final socket = await WebSocket.connect(url.toString());
    _socket = socket;
    /* Deliberately no socket.pingInterval. dart:io closes a WebSocket that does not
       see a pong within one interval, and this server answers a ping frame with
       nothing at all (its frame reader skips opcode 0x9), so setting an interval here
       killed a healthy connection at about twice the interval - measured at 54s with
       a 25s interval. Liveness comes from the JSON ping the socket sends instead,
       which is exactly what the site's own client does. */
    socket.listen(
      (data) {
        if (data is! String) return;
        try {
          final decoded = jsonDecode(data);
          if (decoded is Map) _out.add(Map<String, dynamic>.from(decoded));
        } catch (_) {/* a frame that is not JSON is not ours */}
      },
      onError: (Object e) {
        closeInfo = 'error $e';
        _out.addError(e);
      },
      onDone: () {
        final code = _socket?.closeCode;
        final reason = _socket?.closeReason ?? '';
        closeInfo = code == null ? 'closed' : 'closed $code${reason.isEmpty ? '' : ' $reason'}';
        _out.close();
      },
      cancelOnError: false,
    );
  }

  @override
  void send(String text) => _socket?.add(text);

  @override
  void setPingInterval(Duration? every) {
    /* deliberately nothing: see connect(). Liveness is the JSON ping the socket sends,
       because this server never answers a WebSocket ping frame. */
  }

  @override
  Future<void> close() async {
    await _socket?.close();
    _socket = null;
  }
}

enum LiveSocketState { closed, connecting, open }

/// The connection to the realtime server.
class LiveSocket {
  LiveSocket({
    LiveTokenFetcher? tokenFetcher,
    LiveSocketTransport Function()? transportFactory,
    this.pingEvery = const Duration(seconds: 25),
    this.reconnectCap = const Duration(seconds: 15),
    this.reconnectStep = const Duration(milliseconds: 800),
  })  : tokenFetcher = tokenFetcher ?? fetchRealtimeToken,
        transportFactory = transportFactory ?? (() => IoLiveSocketTransport());

  final LiveTokenFetcher tokenFetcher;
  final LiveSocketTransport Function() transportFactory;
  final Duration pingEvery;
  final Duration reconnectCap;
  final Duration reconnectStep;

  final _listeners = <String, List<void Function(Map<String, dynamic>)>>{};
  final _queue = <String>[];
  final _states = StreamController<LiveSocketState>.broadcast();

  LiveSocketTransport? _transport;
  StreamSubscription<Map<String, dynamic>>? _sub;
  Timer? _pingTimer;
  Timer? _reconnectTimer;
  String _room = '';
  bool _closedByUs = false;
  bool _connecting = false;
  int _attempt = 0;

  LiveSocketState state = LiveSocketState.closed;

  /// Watches the phone itself. A socket that died while the app was in the background has nobody
  /// to notice it: the timer that would retry is frozen with the process, so the room came back
  /// looking open while nothing was connected. On resume the socket reconnects at once instead of
  /// waiting for a tick that may be minutes late.
  AppLifecycleListener? _lifecycle;

  void _watchLifecycle() {
    if (_lifecycle != null) return;
    try {
      _lifecycle = AppLifecycleListener(onResume: _onAppResumed);
    } catch (_) {/* no binding (a pure Dart test): the socket still works, it just cannot watch */}
  }

  void _onAppResumed() {
    if (_closedByUs || _connecting || state == LiveSocketState.open) return;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _attempt = 0;
    _log('socket: app resumed, reconnecting now');
    unawaited(connect(room: _room.isEmpty ? null : _room).catchError((Object _) {}));
  }

  /// The uid the server said this socket belongs to, from `hello`.
  String uid = '';

  /// The socket id the server gave this connection, from `hello`.
  String sid = '';

  bool get isOpen => state == LiveSocketState.open;

  /// The URL this socket actually opened on, with the token masked, and whether the server has
  /// greeted it. `hello` is the only proof the far end can see this socket: a local socket object
  /// that was never greeted is a socket the other side cannot reach.
  String urlOpened = '';
  bool greeted = false;

  /// Where a line about this socket goes: the call screen's own log, so the phone can say what it
  /// opened and why it ended without anyone holding a console.
  void Function(String line)? onLog;

  void _log(String line) => onLog?.call(line);

  /// Why the last connection ended, from the transport (`closed 1006 ...`) or an error.
  String closeInfo = '';

  /// How long a socket may stay ungreeted after the handshake before it is treated as dead. The
  /// server sends `hello` as its first frame, immediately, before anything the client says: a
  /// socket that never gets one is a socket the far end cannot route to, whatever the local state
  /// says.
  Duration helloTimeout = const Duration(seconds: 2);
  Timer? _helloTimer;

  /// Connection state changes, for a screen that wants to show "reconnecting".
  Stream<LiveSocketState> get states => _states.stream;

  /// Listen for one message type. `*` sees every message. Returns a cancel function.
  void Function() on(String type, void Function(Map<String, dynamic> msg) handler) {
    (_listeners[type] = _listeners[type] ?? []).add(handler);
    return () => _listeners[type]?.remove(handler);
  }

  /// Mint a token and open the socket. Safe to call twice.
  ///
  /// [room] is the live post id when this socket is about to host that room: the site
  /// only puts the claim in the token when the caller owns that post, and the server
  /// refuses a create for a room the token was not signed for.
  Future<void> connect({String? room}) async {
    if (state == LiveSocketState.open || _connecting) return;
    _closedByUs = false;
    _watchLifecycle();
    _connecting = true;
    _setState(LiveSocketState.connecting);
    try {
      if (room != null && room.isNotEmpty) _room = room;
      final token = await tokenFetcher(room: _room.isEmpty ? null : _room);
      if (_closedByUs) throw StateError('Realtime socket closed');
      if (!token.isUsable) {
        throw StateError('the site issued no realtime token');
      }
      final transport = transportFactory();
      _transport = transport;
      transport.setPingInterval(pingEvery);
      _sub = transport.messages.listen(
        _onMessage,
        onError: (Object _) => _onDrop(),
        onDone: _onDrop,
        cancelOnError: false,
      );
      final url = Uri.parse('${token.url}?token=${Uri.encodeQueryComponent(token.token)}');
      urlOpened = '${url.scheme}://${url.host}${url.port <= 0 ? '' : ':${url.port}'}${url.path}?token=***';
      greeted = false;
      closeInfo = '';
      _log('socket: opening $urlOpened');
      await transport.connect(url);
      if (_closedByUs) {
        await transport.close();
        throw StateError('Realtime socket closed');
      }
      _setState(LiveSocketState.open);
      _helloTimer?.cancel();
      _helloTimer = Timer(helloTimeout, () {
        if (greeted || _closedByUs) return;
        closeInfo = 'no hello within ${helloTimeout.inSeconds}s';
        _log('socket: $closeInfo');
        _onDrop();
        transport.close();
      });
      _attempt = 0;
      _flush();
      _startPing();
    } catch (e) {
      /* A 200 instead of 101 is the server answering with a page: dart:io says the connection was
         not upgraded. Name it, so the screen and the log say what happened instead of "closed". */
      final text = e.toString();
      if (text.contains('not upgraded') || text.contains('200')) {
        closeInfo = 'the server answered without upgrading the socket (HTTP 200)';
        _log('socket: $closeInfo');
      }
      _connecting = false;
      _setState(LiveSocketState.closed);
      _scheduleReconnect();
      rethrow;
    }
    _connecting = false;
  }

  /// Send one message. Anything sent while the socket is down waits and goes out in order
  /// when it opens, which is how the site's own client behaves.
  void send(String type, [Map<String, dynamic> payload = const {}]) {
    final msg = <String, dynamic>{'type': type, ...payload};
    final text = jsonEncode(msg);
    if (state != LiveSocketState.open || _transport == null) {
      _queue.add(text);
      return;
    }
    try {
      _transport!.send(text);
    } catch (_) {
      _queue.add(text);
    }
  }

  /// Close for good: no reconnect, no ping, nothing queued afterwards.
  Future<void> close() async {
    _lifecycle?.dispose();
    _lifecycle = null;
    _helloTimer?.cancel();
    _helloTimer = null;
    _closedByUs = true;
    _reconnectTimer?.cancel();
    _pingTimer?.cancel();
    await _sub?.cancel();
    _sub = null;
    await _transport?.close();
    _transport = null;
    _queue.clear();
    _setState(LiveSocketState.closed);
  }

  /// Reconnect on purpose, for a token about to expire or a screen coming back to life.
  Future<void> reconnect({String? room}) async {
    await close();
    _closedByUs = false;
    await connect(room: room);
  }

  void _flush() {
    final pending = List<String>.from(_queue);
    _queue.clear();
    for (final text in pending) {
      try {
        _transport?.send(text);
      } catch (_) {
        _queue.add(text);
      }
    }
  }

  void _startPing() {
    _pingTimer?.cancel();
    if (pingEvery <= Duration.zero) return;
    _pingTimer = Timer.periodic(pingEvery, (_) {
      /* the server records that a socket spoke and reaps one silent for 70s; the site's
         own client sends exactly this every 25s for the same reason */
      if (state == LiveSocketState.open) send('ping');
    });
  }

  void _onMessage(Map<String, dynamic> msg) {
    final type = msg['type'];
    if (type is! String || type.isEmpty) return;
    if (type == 'hello') {
      uid = '${msg['uid'] ?? ''}';
      sid = '${msg['sid'] ?? ''}';
      greeted = true;
      _helloTimer?.cancel();
      _log('socket: server hello uid=${uid.isEmpty ? '?' : uid} sid=${sid.isEmpty ? '?' : sid}');
    }
    final handlers = <void Function(Map<String, dynamic>)>[
      ...?_listeners[type],
      ...?_listeners['*'],
    ];
    for (final h in handlers) {
      try {
        h(msg);
      } catch (_) {/* one listener throwing must not stop the others */}
    }
  }

  void _onDrop() {
    if (state == LiveSocketState.closed) return;
    _helloTimer?.cancel();
    _helloTimer = null;
    final t = _transport;
    if (t is IoLiveSocketTransport && t.closeInfo.isNotEmpty) closeInfo = t.closeInfo;
    if (closeInfo.isEmpty) closeInfo = 'closed without a code';
    _log('socket: $closeInfo');
    _pingTimer?.cancel();
    _sub?.cancel();
    _sub = null;
    _transport = null;
    _setState(LiveSocketState.closed);
    if (!_closedByUs) {
      /* A dropped connection is not a refusal: the server went away (EPIPE) or the phone lost the
         network. Waiting out a growing backoff left the room dead for half a minute, so the attempt
         count starts again and the first retry comes at the base step. The cap still stops a loop. */
      if (!closeInfo.startsWith('closed 1')) _attempt = 0;
      _scheduleReconnect();
    }
  }

  void _scheduleReconnect() {
    if (_closedByUs || _reconnectTimer != null) return;
    _attempt += 1;
    final wait = reconnectStep * _attempt;
    final capped = wait > reconnectCap ? reconnectCap : wait;
    _reconnectTimer = Timer(capped, () async {
      _reconnectTimer = null;
      try {
        await connect(room: _room.isEmpty ? null : _room);
        _emitLocal('reconnected', const {});
      } catch (_) {
        _scheduleReconnect();
      }
    });
  }

  /// A message this side invents for its own screens, delivered like any other.
  void _emitLocal(String type, Map<String, dynamic> payload) {
    _onMessage(<String, dynamic>{'type': type, ...payload});
  }

  void _setState(LiveSocketState next) {
    if (state == next) return;
    state = next;
    if (!_states.isClosed) _states.add(next);
  }
}

/// What a refused token request means.
///
/// The site answers **401 `invalid or expired session token`** for a dead session. That is a
/// sign-in, not a broken socket: read as a transport failure, a call that can never open says
/// nothing about why, and the person sees a call that does not ring.
LiveSocketRefused liveTokenRefusal(int status) => status == 401
    ? const LiveSocketRefused('the session has expired', 401, needsSignIn: true)
    : LiveSocketRefused('the site refused a realtime token ($status)', status);

/// Ask the site for a realtime token.
///
/// The endpoint is on the site root, not under /apis/php: `is_ajax()` runs before the
/// session check there, so the request must carry `X-Requested-With`, and the app
/// authenticates with its own `x-auth-token` rather than a cookie. A token lasts an
/// hour; [LiveToken.refreshAt] says when to mint another.
Future<LiveToken> fetchRealtimeToken({String? room}) async {
  final base = '${config.apiURL}/includes/ajax/chat/realtime_token.php';
  final uri = Uri.parse(base).replace(queryParameters: room == null ? null : {'room': room});
  final client = HttpClient();
  try {
    final req = await client.getUrl(uri);
    req.headers.set('X-Requested-With', 'XMLHttpRequest');
    req.headers.set('Accept', 'application/json');
    final auth = await _authToken();
    if (auth.isNotEmpty) req.headers.set('x-auth-token', auth);
    final res = await req.close();
    final body = await res.transform(utf8.decoder).join();
    if (res.statusCode != 200) throw liveTokenRefusal(res.statusCode);
    final decoded = jsonDecode(body);
    if (decoded is! Map) {
      throw const LiveSocketRefused('the token answer was not an object', 200);
    }
    final map = Map<String, dynamic>.from(decoded);
    final data = map['data'] is Map ? Map<String, dynamic>.from(map['data'] as Map) : map;
    final token = '${data['token'] ?? ''}'.trim();
    if (token.isEmpty) {
      /* signed out: the site answers 200 with a callback that opens its login modal
         ({"callback":"modal('#modal-login')"}) rather than an error. That is not a
         transport failure and must not be retried in a loop. */
      final callback = '${map['callback'] ?? data['callback'] ?? ''}'.trim();
      final message = '${data['message'] ?? map['message'] ?? ''}'.trim();
      throw LiveSocketRefused(
        message.isNotEmpty ? message : 'not signed in',
        200,
        needsSignIn: callback.isNotEmpty || message.isEmpty,
      );
    }
    return LiveToken(
      token: token,
      uid: '${data['uid'] ?? ''}',
      expiresIn: int.tryParse('${data['expires_in'] ?? 3600}') ?? 3600,
      url: '${data['url'] ?? 'wss://live.alsrori.com/'}'.trim().isEmpty
          ? 'wss://live.alsrori.com/'
          : '${data['url']}'.trim(),
    );
  } finally {
    client.close(force: true);
  }
}

/// The stored app session, read the same way the rest of the app reads it.
Future<String> Function() _authToken = () async => await getSharedPref('x-auth-token') ?? '';

/// A test, or a screen after sign-in, can point this at the stored token.
void setRealtimeAuthTokenReader(Future<String> Function() reader) => _authToken = reader;

/// The site refused to issue a token, or the socket was refused.
class LiveSocketRefused implements Exception {
  final String message;
  final int statusCode;

  /// True when the site did not know this caller at all, rather than refusing the token.
  final bool needsSignIn;
  const LiveSocketRefused(this.message, this.statusCode, {this.needsSignIn = false});
  @override
  String toString() => 'LiveSocketRefused($statusCode): $message';
}
