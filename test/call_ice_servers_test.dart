import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/utilities/call_api.dart';
import 'package:alsrori_app/utilities/call_socket.dart';
import 'package:alsrori_app/utilities/call_socket_engine.dart';
import 'package:alsrori_app/utilities/live_mesh.dart';
import 'package:alsrori_app/utilities/live_socket.dart';

/// What a call is given to get through a network, and proof that the engine hands it over.
///
/// A peer with no ICE servers can only offer host candidates, which connects on one network
/// and fails across NAT. The site's own client says the same in its header comment, and its
/// page ships the list this file checks.

class _FakeTransport implements LiveSocketTransport {
  final _in = StreamController<Map<String, dynamic>>.broadcast();
  final sent = <String>[];

  @override
  Stream<Map<String, dynamic>> get messages => _in.stream;

  @override
  Future<void> connect(Uri url) async {}

  @override
  void send(String text) => sent.add(text);

  @override
  void setPingInterval(Duration? every) {}

  @override
  Future<void> close() async => _in.close();
}

class _RecordingPeer implements LivePeer {
  final calls = <String>[];

  @override
  Future<String> createOffer() async {
    calls.add('createOffer');
    return 'v=0\r\noffer';
  }

  @override
  Future<String> createAnswer() async => 'v=0\r\nanswer';

  @override
  Future<void> setLocal(String sdp, {required String type}) async {}

  @override
  Future<void> setRemote(String sdp, {required String type}) async {}

  @override
  Future<void> addLocalTracks(Object stream) async {}

  @override
  Future<void> addIce(Map<String, dynamic> candidate) async {}

  @override
  Future<void> capVideoBitrate(int bitsPerSecond) async {}

  @override
  String? get localSdp => null;

  @override
  bool get hasRemote => false;

  @override
  void onRemoteStream(void Function(Object stream) handler) {}

  @override
  void onIce(void Function(Map<String, dynamic> candidate) handler) {}

  @override
  Future<void> close() async {}
}

void main() {
  test('the site answer is read as a list of servers, and a relay is visible in it', () {
    final servers = parseIceServers({
      'ice': [
        {'urls': 'stun:stun.cloudflare.com:3478'},
        {
          'urls': ['turn:turn.cloudflare.com:3478?transport=udp'],
          'username': 'u',
          'credential': 'c',
        },
        {'no_urls': true},
      ],
    });
    expect(servers, hasLength(2));
    expect(describeIceServers(servers), '2 servers, turn: yes (1)');
    /* the credential fields have to survive: a TURN entry without username and credential is
       rejected by WebRTC and the call silently loses its relay */
    expect(servers.last['username'], 'u');
    expect(servers.last['credential'], 'c');
  });

  test('a STUN only answer says so, and a wrapped answer is still read', () {
    final servers = parseIceServers({
      'data': {
        'ice': [
          {'urls': 'stun:stun.l.google.com:19302'},
        ],
      },
    });
    expect(servers, hasLength(1));
    expect(describeIceServers(servers), '1 servers, turn: no');
    expect(parseIceServers({'callback': "modal('#modal-login')"}), isEmpty);
    expect(parseIceServers(null), isEmpty);
  });

  test('the fallback list is the public STUN list the site ships', () {
    final urls = callIceFallback.map((e) => '${e['urls']}').toList();
    expect(urls, contains('stun:stun.l.google.com:19302'));
    expect(urls, contains('stun:stun1.l.google.com:19302'));
    expect(urls, contains('stun:stun.cloudflare.com:3478'));
    expect(urls.where((u) => u.startsWith('turn')), isEmpty);
  });

  test('the peer connection is built with those servers, not with an empty list', () async {
    final transport = _FakeTransport();
    final socket = LiveSocket(
      tokenFetcher: ({String? room}) async =>
          const LiveToken(token: 'tok', uid: '42', expiresIn: 3600),
      transportFactory: () => transport,
    );

    List<Map<String, dynamic>>? given;
    final fromSite = <Map<String, dynamic>>[
      {'urls': 'turn:turn.cloudflare.com:3478?transport=udp', 'username': 'u', 'credential': 'c'},
    ];
    final call = SocketCall(
      socket: socket,
      iceServers: fromSite,
      peerFactory: (servers) {
        given = servers;
        return _RecordingPeer();
      },
      getMedia: (_) async => null,
    );

    await call.start(uid: '77', id: 'c1', video: false);

    expect(given, isNotNull);
    expect(given, hasLength(1));
    expect(given!.first['urls'], fromSite.first['urls']);
    expect(given!.first['credential'], 'c');

    await call.dispose();
    await socket.close();
  });

  test('the credential lifetime is read when the site states it, and never guessed', () {
    expect(parseIceTtl({'ice': <Object>[], 'ttl': 86400}), 86400);
    expect(parseIceTtl({'data': {'ice': <Object>[], 'expires_in': '3600'}}), 3600);
    expect(parseIceTtl({'ice': <Object>[]}), isNull);
    expect(parseIceTtl({'ttl': 'soon'}), isNull);
    expect(parseIceTtl(null), isNull);
  });

  test('on Agora a ticket needs its Agora fields; on our signalling only the two people', () {
    CallTicket ticket({String room = '', String token = '', String appId = '', String caller = '2', String to = '2'}) =>
        CallTicket(
          callId: 'c1',
          isVideo: false,
          room: room,
          token: token,
          appId: appId,
          uid: '1',
          callerId: caller,
          callerName: 'x',
          callerPicture: '',
          toUserId: to,
          createdTime: '',
        );

    /* the app ships on the site's own signalling, so the bare ticket is a call that can start */
    expect(ticket(room: 'r', token: 't', appId: 'a').isUsable, isTrue);
    expect(ticket().isUsable, isTrue);

    /* the Agora rule is still what a build on Agora would use, and it is still right there */
    socketCallsEnabled = false;
    addTearDown(() => socketCallsEnabled = true);
    expect(ticket(room: 'r', token: 't', appId: 'a').isUsable, isTrue);
    expect(ticket().isUsable, isFalse);
    socketCallsEnabled = true;

    /* our signalling: the room, the token and the app id are Agora's fields and mean nothing, so
       the same bare ticket is a call that can start */
    expect(ticket().isUsable, isTrue);
    expect(ticket(room: 'r', token: 't', appId: 'a').isUsable, isTrue);
    /* but a call with nobody at the other end is still not a call */
    expect(ticket(caller: '', to: '').isUsable, isFalse);
  });
}
