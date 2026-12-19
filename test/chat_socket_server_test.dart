import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/utilities/chat_socket.dart';
import 'package:alsrori_app/utilities/live_socket.dart';

/// Chat over the socket, proven against the production server code running locally on
/// 127.0.0.1:3999 with ALR_SECRET=local-test-key-not-a-production-secret.

const _key = 'local-test-key-not-a-production-secret';
const _host = '127.0.0.1:3999';
const _cid = '55';

String mintToken({required int uid, List<String> cids = const [_cid], int ttl = 3600}) {
  String b64(List<int> bytes) => base64Url.encode(bytes).replaceAll('=', '');
  final header = b64(utf8.encode(jsonEncode({'alg': 'HS256', 'typ': 'JWT'})));
  final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
  final payload = <String, dynamic>{'uid': uid, 'cids': cids, 'exp': now + ttl, 'iat': now};
  final body = b64(utf8.encode(jsonEncode(payload)));
  final sig = Hmac(sha256, utf8.encode(_key)).convert(utf8.encode('$header.$body')).bytes;
  return '$header.$body.${b64(sig)}';
}

ChatSocket chatFor(int uid, {List<String> cids = const [_cid]}) => ChatSocket(
      socket: LiveSocket(
        tokenFetcher: ({String? room}) async => LiveToken(
          token: mintToken(uid: uid, cids: cids),
          uid: '$uid',
          url: 'ws://$_host/',
        ),
        transportFactory: IoLiveSocketTransport.new,
        pingEvery: const Duration(seconds: 25),
      ),
    );

Future<ChatPushEvent> next(ChatSocket chat, bool Function(ChatPushEvent) test,
    {Duration within = const Duration(seconds: 6), String? what}) {
  final done = Completer<ChatPushEvent>();
  late StreamSubscription<ChatPushEvent> sub;
  sub = chat.events.listen((e) {
    if (test(e) && !done.isCompleted) done.complete(e);
  });
  return done.future.timeout(within, onTimeout: () {
    sub.cancel();
    throw TestFailure('no ${what ?? 'matching event'} within ${within.inSeconds}s');
  }).whenComplete(() => sub.cancel());
}

void main() {
  test('typing reaches the other side of the thread', () async {
    final a = chatFor(8001);
    final b = chatFor(8002);
    addTearDown(() async {
      await b.dispose();
      await a.dispose();
    });
    await a.open();
    await b.open();
    a.join(_cid);
    b.join(_cid);
    await Future<void>.delayed(const Duration(milliseconds: 150));

    final seen = next(b, (e) => e.kind == ChatPushKind.typing && e.typing, what: 'typing');
    a.typing(_cid, on: true);
    final event = await seen;

    expect(event.uid, '8001');
    expect(event.conversationId, _cid);
  });

  test('a relayed message arrives with its html and mid', () async {
    final a = chatFor(8003);
    final b = chatFor(8004);
    addTearDown(() async {
      await b.dispose();
      await a.dispose();
    });
    await a.open();
    await b.open();
    a.join(_cid);
    b.join(_cid);
    await Future<void>.delayed(const Duration(milliseconds: 150));

    final seen = next(b, (e) => e.kind == ChatPushKind.message, what: 'the message');
    a.message(_cid, html: '<div class="msg">hello</div>', mid: 'm-1');
    final event = await seen;

    expect(event.uid, '8003');
    expect(event.mid, 'm-1');
    expect(event.html, contains('hello'));
  });

  test('a read receipt carries the id it read up to', () async {
    final a = chatFor(8005);
    final b = chatFor(8006);
    addTearDown(() async {
      await b.dispose();
      await a.dispose();
    });
    await a.open();
    await b.open();
    a.join(_cid);
    b.join(_cid);
    await Future<void>.delayed(const Duration(milliseconds: 150));

    final seen = next(a, (e) => e.kind == ChatPushKind.read, what: 'the read receipt');
    b.read(_cid, 4210);
    final event = await seen;

    expect(event.uid, '8006');
    expect(event.upto, 4210);
  });

  test('the server refuses a thread the token was not minted for', () async {
    final a = chatFor(8007, cids: const ['999']);
    addTearDown(a.dispose);
    await a.open();

    final errored = a.socket.on('error', (_) {});
    addTearDown(errored);
    final refusal = Completer<Map<String, dynamic>>();
    a.socket.on('error', (m) {
      if (!refusal.isCompleted) refusal.complete(m);
    });

    a.join(_cid);
    final msg = await refusal.future.timeout(const Duration(seconds: 6));
    expect('${msg['error']}', 'forbidden');
    expect(a.joined, isNot(contains(_cid)), reason: 'a refused thread is dropped from the joined set');
  });

  test('a thread outside the joined set is not delivered to the screens', () async {
    final a = chatFor(8008);
    final b = chatFor(8009);
    addTearDown(() async {
      await b.dispose();
      await a.dispose();
    });
    await a.open();
    await b.open();
    b.join(_cid);
    await Future<void>.delayed(const Duration(milliseconds: 150));

    final seen = <ChatPushEvent>[];
    final sub = a.events.listen(seen.add);
    addTearDown(sub.cancel);

    b.message(_cid, html: '<div>not for a</div>', mid: 'm-2');
    await Future<void>.delayed(const Duration(milliseconds: 400));

    expect(seen, isEmpty, reason: 'a is not in the thread, so nothing surfaces');
  });

  test('a reconnect rejoins the threads it was in', () async {
    final a = chatFor(8010);
    final b = chatFor(8011);
    addTearDown(() async {
      await b.dispose();
      await a.dispose();
    });
    await a.open();
    await b.open();
    a.join(_cid);
    b.join(_cid);
    await Future<void>.delayed(const Duration(milliseconds: 150));

    /* pull the connection out from under a; it reconnects and must rejoin the thread */
    await a.socket.reconnect();
    await Future<void>.delayed(const Duration(milliseconds: 300));

    final seen = next(b, (e) => e.kind == ChatPushKind.message, what: 'a message after the rejoin');
    a.message(_cid, html: '<div>after reconnect</div>', mid: 'm-3');
    final event = await seen;
    expect(event.html, contains('after reconnect'));
  }, timeout: const Timeout(Duration(minutes: 1)));
}
