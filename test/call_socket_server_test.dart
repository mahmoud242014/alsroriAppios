import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/utilities/call_socket.dart';
import 'package:alsrori_app/utilities/live_mesh.dart';
import 'package:alsrori_app/utilities/live_socket.dart';

/// The call signalling, proven against the production server code running locally on
/// 127.0.0.1:3999 with ALR_SECRET=local-test-key-not-a-production-secret.
/// The peers are fakes: this proves offer, answer, ICE, decline and hangup routing.
/// Whether a picture crosses between two phones is the device test.

const _key = 'local-test-key-not-a-production-secret';
const _host = '127.0.0.1:3999';

String mintToken({required int uid, int ttl = 3600}) {
  String b64(List<int> bytes) => base64Url.encode(bytes).replaceAll('=', '');
  final header = b64(utf8.encode(jsonEncode({'alg': 'HS256', 'typ': 'JWT'})));
  final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
  final body = b64(utf8.encode(jsonEncode({'uid': uid, 'cids': <String>[], 'exp': now + ttl, 'iat': now})));
  final sig = Hmac(sha256, utf8.encode(_key)).convert(utf8.encode('$header.$body')).bytes;
  return '$header.$body.${b64(sig)}';
}

class FakePeer implements LivePeer {
  final calls = <String>[];
  final ice = <Map<String, dynamic>>[];
  void Function(Object)? _onStream;
  void Function(Map<String, dynamic>)? _onIce;
  String? _local;
  bool _remote = false;

  @override
  Future<String> createOffer() async {
    calls.add('createOffer');
    return 'v=0\r\noffer';
  }

  @override
  Future<String> createAnswer() async {
    calls.add('createAnswer');
    return 'v=0\r\nanswer';
  }

  @override
  Future<void> setLocal(String sdp, {required String type}) async {
    calls.add('setLocal:$type');
    _local = sdp;
  }

  @override
  Future<void> setRemote(String sdp, {required String type}) async {
    calls.add('setRemote:$type');
    _remote = true;
  }

  @override
  String? get localSdp => _local;

  @override
  bool get hasRemote => _remote;

  @override
  Future<void> addIce(Map<String, dynamic> candidate) async {
    calls.add('addIce');
    ice.add(candidate);
  }

  @override
  Future<void> addLocalTracks(Object stream) async => calls.add('addTracks');

  @override
  Future<void> capVideoBitrate(int b) async => calls.add('cap:$b');

  @override
  Future<void> close() async => calls.add('close');

  @override
  void onRemoteStream(void Function(Object stream) handler) => _onStream = handler;

  @override
  void onIce(void Function(Map<String, dynamic> candidate) handler) => _onIce = handler;

  void emitStream() => _onStream?.call(Object());
  void emitIce() => _onIce?.call({'candidate': 'c1', 'sdpMid': '0', 'sdpMLineIndex': 0});
}

class Side {
  Side(this.uid) {
    socket = LiveSocket(
      tokenFetcher: ({String? room}) async => LiveToken(
        token: mintToken(uid: uid),
        uid: '$uid',
        url: 'ws://$_host/',
      ),
      transportFactory: IoLiveSocketTransport.new,
      pingEvery: const Duration(seconds: 25),
    );
    call = SocketCall(
      socket: socket,
      peerFactory: (_) {
        final p = FakePeer();
        peers.add(p);
        return p;
      },
      getMedia: (video) async => null,
    );
  }

  final int uid;
  late final LiveSocket socket;
  late final SocketCall call;
  final peers = <FakePeer>[];

  Future<void> close() async {
    await call.dispose();
    await socket.close();
  }
}

Future<void> waitFor(bool Function() test, {Duration within = const Duration(seconds: 6), String? what}) async {
  final end = DateTime.now().add(within);
  while (DateTime.now().isBefore(end)) {
    if (test()) return;
    await Future<void>.delayed(const Duration(milliseconds: 25));
  }
  throw TestFailure('timed out waiting for ${what ?? 'condition'}');
}

void main() {
  test('an offer reaches the callee, is answered, and both sides settle', () async {
    final caller = Side(9101);
    final callee = Side(9102);
    addTearDown(() async {
      await callee.close();
      await caller.close();
    });
    await caller.socket.connect();
    await callee.socket.connect();
    callee.call.listen();

    await caller.call.start(uid: '9102', id: 'call-1', video: true);

    /* the callee sees the offer and its state moves to calling */
    await waitFor(() => callee.call.state == SocketCallState.calling, what: 'the callee to see the offer');
    expect(callee.call.callId, 'call-1');
    expect(callee.call.peerUid, '9101');

    await callee.call.answer();
    await waitFor(() => callee.peers.isNotEmpty && callee.peers.first.calls.contains('setLocal:answer'),
        what: 'the callee to answer');
    await waitFor(() => caller.peers.first.calls.contains('setRemote:answer'),
        what: 'the caller to take the answer');

    /* a remote stream moves the call to connected */
    caller.peers.first.emitStream();
    await waitFor(() => caller.call.state == SocketCallState.connected, what: 'the call to connect');
  }, timeout: const Timeout(Duration(minutes: 1)));

  test('ICE crosses both ways during a call', () async {
    final caller = Side(9103);
    final callee = Side(9104);
    addTearDown(() async {
      await callee.close();
      await caller.close();
    });
    await caller.socket.connect();
    await callee.socket.connect();
    callee.call.listen();

    await caller.call.start(uid: '9104', id: 'call-2', video: false);
    await waitFor(() => callee.call.state == SocketCallState.calling);
    await callee.call.answer();
    await waitFor(() => caller.peers.first.calls.contains('setRemote:answer'));

    caller.peers.first.emitIce();
    callee.peers.first.emitIce();

    await waitFor(() => callee.peers.first.ice.isNotEmpty, what: 'the caller candidate at the callee');
    await waitFor(() => caller.peers.first.ice.isNotEmpty, what: 'the callee candidate at the caller');
  }, timeout: const Timeout(Duration(minutes: 1)));

  test('a decline ends the call at both ends', () async {
    final caller = Side(9105);
    final callee = Side(9106);
    addTearDown(() async {
      await callee.close();
      await caller.close();
    });
    await caller.socket.connect();
    await callee.socket.connect();
    callee.call.listen();

    await caller.call.start(uid: '9106', id: 'call-3', video: true);
    await waitFor(() => callee.call.state == SocketCallState.calling);

    callee.call.decline();
    await waitFor(() => caller.call.state == SocketCallState.ended, what: 'the caller to learn it was declined');
  }, timeout: const Timeout(Duration(minutes: 1)));

  test('calling somebody with no socket ends instead of ringing into nothing', () async {
    final caller = Side(9107);
    addTearDown(caller.close);
    await caller.socket.connect();

    await caller.call.start(uid: '999999', id: 'call-4', video: true);
    await waitFor(() => caller.call.state == SocketCallState.ended,
        what: 'the undelivered call to end', within: const Duration(seconds: 8));
  }, timeout: const Timeout(Duration(minutes: 1)));

  test('hanging up closes the peer and tells the other side', () async {
    final caller = Side(9108);
    final callee = Side(9109);
    addTearDown(() async {
      await callee.close();
      await caller.close();
    });
    await caller.socket.connect();
    await callee.socket.connect();
    callee.call.listen();

    await caller.call.start(uid: '9109', id: 'call-5', video: true);
    await waitFor(() => callee.call.state == SocketCallState.calling);
    await callee.call.answer();
    await waitFor(() => caller.peers.first.calls.contains('setRemote:answer'));

    final callerPeer = caller.peers.first;
    caller.call.hangup();
    await waitFor(() => callerPeer.calls.contains('close'), what: 'the caller peer to close');
    await waitFor(() => callee.call.state == SocketCallState.ended, what: 'the callee to be told');
  }, timeout: const Timeout(Duration(minutes: 1)));
}
