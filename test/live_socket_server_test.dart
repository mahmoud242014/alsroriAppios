import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/utilities/live_socket.dart';

/// The transport, proven against the production server code running locally.
///
/// This test needs `alsrori-live-server.js` running on 127.0.0.1:3999 with a known
/// signing key; the script beside this file starts it. It is the real server, not a
/// mock: the messages, the limits, the reaper and the room rules are the production
/// ones. What it cannot prove is the site's own token endpoint or the production host,
/// because both need a signed-in account; those belong to the device test.

const _key = 'local-test-key-not-a-production-secret';
const _host = '127.0.0.1:3999';

/// The same token the site mints: HS256 over base64url header and body.
String mintToken({required int uid, String? room, int ttl = 3600}) {
  String b64(List<int> bytes) => base64Url.encode(bytes).replaceAll('=', '');
  final header = b64(utf8.encode(jsonEncode({'alg': 'HS256', 'typ': 'JWT'})));
  final payload = <String, dynamic>{
    'uid': uid,
    'cids': <String>[],
    'exp': DateTime.now().millisecondsSinceEpoch ~/ 1000 + ttl,
    'iat': DateTime.now().millisecondsSinceEpoch ~/ 1000,
  };
  if (room != null) payload['room'] = room;
  final body = b64(utf8.encode(jsonEncode(payload)));
  final sig = Hmac(sha256, utf8.encode(_key)).convert(utf8.encode('$header.$body')).bytes;
  return '$header.$body.${b64(sig)}';
}

LiveTokenFetcher fetcherFor(int uid, {String? room}) => ({String? room}) async {
      return LiveToken(
        token: mintToken(uid: uid, room: room ?? room),
        uid: '$uid',
        expiresIn: 3600,
        url: 'ws://$_host/',
      );
    };

/// Wait for the next message of a type, or fail the test.
Future<Map<String, dynamic>> next(LiveSocket s, String type,
    {Duration within = const Duration(seconds: 8)}) {
  final done = Completer<Map<String, dynamic>>();
  late void Function() off;
  off = s.on(type, (m) {
    if (!done.isCompleted) done.complete(m);
    off();
  });
  return done.future.timeout(within, onTimeout: () {
    off();
    throw TestFailure('no $type within ${within.inSeconds}s');
  });
}

void main() {
  test('a room end to end: create, join, chat, promote, remove', () async {
    final host = LiveSocket(tokenFetcher: fetcherFor(1001), pingEvery: const Duration(seconds: 25));
    final viewer = LiveSocket(tokenFetcher: fetcherFor(2002), pingEvery: const Duration(seconds: 25));
    addTearDown(() async {
      await viewer.close();
      await host.close();
    });

    await host.connect(room: '777001');
    final helloHost = await next(host, 'hello');
    expect('${helloHost['uid']}', '1001');
    expect('${helloHost['sid']}'.isNotEmpty, isTrue, reason: 'hello must carry a socket id');

    final created = next(host, 'live:created');
    host.send('live:create', {'title': 'test room', 'privacy': 'open', 'roomId': '777001'});
    final createdMsg = await created;
    expect('${createdMsg['roomId']}', '777001');
    expect('${createdMsg['hostUid']}', '1001');

    await viewer.connect();
    final joined = next(viewer, 'live:joined');
    final history = next(viewer, 'live:chat_history');
    viewer.send('live:join', {'roomId': '777001'});
    final joinedMsg = await joined;
    expect('${joinedMsg['roomId']}', '777001');
    expect('${joinedMsg['hostUid']}', '1001');
    expect(joinedMsg['privacy'], 'open');
    expect(joinedMsg['waiting'], false);
    expect((joinedMsg['viewers'] as List).map((e) => '$e'), contains('1001'));
    final historyMsg = await history;
    expect(historyMsg['messages'], isA<List>());

    /* the host learns somebody arrived, and gets the roster */
    final roster = await next(host, 'live:roster');
    final rosterEntries = (roster['viewers'] as List).cast<Map>();
    expect(rosterEntries.map((e) => '${e['uid']}'), containsAll(['1001', '2002']));
    final viewerEntry = rosterEntries.firstWhere((e) => '${e['uid']}' == '2002');
    expect(viewerEntry['role'], 'viewer');
    expect(viewerEntry.containsKey('joinedAt'), isTrue);

    /* chat goes over the socket, to everyone including the sender */
    final chatOnHost = next(host, 'live:chat');
    final chatOnViewer = next(viewer, 'live:chat');
    viewer.send('live:chat', {'roomId': '777001', 'text': 'hello room', 'mid': 'm1'});
    expect((await chatOnHost)['text'], 'hello room');
    expect((await chatOnViewer)['text'], 'hello room');

    /* the host promotes the viewer to guest */
    final roleMsg = next(viewer, 'live:role');
    host.send('live:promote', {'roomId': '777001', 'uid': 2002, 'role': 'guest'});
    expect((await roleMsg)['role'], 'guest');

    /* and then removes them: live:removed to the viewer, webrtc:close to everyone */
    final removed = next(viewer, 'live:removed');
    final closeOnHost = next(host, 'webrtc:close');
    host.send('live:remove', {'roomId': '777001', 'uid': 2002});
    await removed;
    expect('${(await closeOnHost)['uid']}', '2002');
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('a bad token is refused at the upgrade and the client backs off', () async {
    final socket = LiveSocket(
      tokenFetcher: ({String? room}) async => LiveToken(
        token: 'not.a.token',
        url: 'ws://$_host/',
      ),
      transportFactory: IoLiveSocketTransport.new,
      reconnectStep: const Duration(milliseconds: 50),
    );
    addTearDown(socket.close);
    await expectLater(socket.connect(), throwsA(anything));
    expect(socket.isOpen, isFalse);
  });

  test('the 25 second ping keeps the socket alive past the 70 second reap', () async {
    final socket = LiveSocket(tokenFetcher: fetcherFor(3003), pingEvery: const Duration(seconds: 25));
    addTearDown(socket.close);
    await socket.connect();
    await next(socket, 'hello');

    /* the server reaps a socket silent for 70s; nothing but our own ping is sent here */
    await Future<void>.delayed(const Duration(seconds: 80));
    expect(socket.state, LiveSocketState.open, reason: 'the ping must hold the socket');
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('a dropped socket comes back on its own with a fresh token', () async {
    var mints = 0;
    final transports = <IoLiveSocketTransport>[];
    final socket = LiveSocket(
      tokenFetcher: ({String? room}) async {
        mints += 1;
        return LiveToken(
          token: mintToken(uid: 4004),
          uid: '4004',
          url: 'ws://$_host/',
        );
      },
      transportFactory: () {
        final t = IoLiveSocketTransport();
        transports.add(t);
        return t;
      },
      reconnectStep: const Duration(milliseconds: 100),
      reconnectCap: const Duration(milliseconds: 200),
    );
    addTearDown(socket.close);

    await socket.connect();
    final firstHello = await next(socket, 'hello');
    expect('${firstHello['uid']}', '4004');

    /* the connection goes away underneath the client, the way a network drop does */
    final secondHello = next(socket, 'hello');
    await transports.first.close();
    final msg = await secondHello;

    expect('${msg['uid']}', '4004');
    expect(socket.state, LiveSocketState.open);
    expect(mints, greaterThanOrEqualTo(2), reason: 'a reconnect must mint a new token');
  }, timeout: const Timeout(Duration(minutes: 1)));
}
