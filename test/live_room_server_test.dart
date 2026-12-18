import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/utilities/live_room.dart';
import 'package:alsrori_app/utilities/live_socket.dart';

/// The room layer, proven against the production server code running locally on
/// 127.0.0.1:3999 with a known key. Run scripts/live_server_test.sh, or start
/// alsrori-live-server.js with ALR_SECRET=local-test-key-not-a-production-secret.

const _key = 'local-test-key-not-a-production-secret';
const _host = '127.0.0.1:3999';

String mintToken({required int uid, String? room, int ttl = 3600}) {
  String b64(List<int> bytes) => base64Url.encode(bytes).replaceAll('=', '');
  final header = b64(utf8.encode(jsonEncode({'alg': 'HS256', 'typ': 'JWT'})));
  final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
  final payload = <String, dynamic>{
    'uid': uid,
    'cids': <String>[],
    'exp': now + ttl,
    'iat': now,
  };
  if (room != null) payload['room'] = room;
  final body = b64(utf8.encode(jsonEncode(payload)));
  final sig = Hmac(sha256, utf8.encode(_key)).convert(utf8.encode('$header.$body')).bytes;
  return '$header.$body.${b64(sig)}';
}

/// A socket for one uid, with its transports kept so a test can pull the connection
/// out from under it the way a network drop would.
class Side {
  Side(this.uid, {Duration pingEvery = const Duration(seconds: 25)}) {
    socket = LiveSocket(
      tokenFetcher: ({String? room}) async => LiveToken(
        token: mintToken(uid: uid, room: room),
        uid: '$uid',
        url: 'ws://$_host/',
      ),
      transportFactory: () {
        final t = IoLiveSocketTransport();
        transports.add(t);
        return t;
      },
      pingEvery: pingEvery,
      reconnectStep: const Duration(milliseconds: 100),
      reconnectCap: const Duration(milliseconds: 200),
    );
    room = LiveRoom(socket: socket, ownsSocket: false);
  }

  final int uid;
  late final LiveSocket socket;
  late final LiveRoom room;
  final transports = <IoLiveSocketTransport>[];

  Future<void> drop() => transports.last.close();
}

Future<LiveRoomState> until(LiveRoom room, bool Function(LiveRoomState) test,
    {Duration within = const Duration(seconds: 8), String? what}) {
  if (test(room.state)) return Future.value(room.state);
  final done = Completer<LiveRoomState>();
  late StreamSubscription<LiveRoomState> sub;
  sub = room.states.listen((s) {
    if (test(s) && !done.isCompleted) done.complete(s);
  });
  return done.future.timeout(within, onTimeout: () {
    sub.cancel();
    throw TestFailure('never reached ${what ?? 'the expected state'}; last was '
        '${room.state.phase} role=${room.state.myRole} members=${room.state.members} '
        'error=${room.state.lastError}');
  }).whenComplete(() => sub.cancel());
}

void main() {
  test('a host alone in a closed room stands up before anyone is approved', () async {
    final host = Side(5005);
    addTearDown(() async {
      await host.room.dispose();
      await host.socket.close();
    });

    await host.room.host(roomId: '880001', title: 'closed room', privacy: 'closed');
    final s = await until(host.room, (s) => s.phase == LivePhase.joined,
        what: 'the host to be in his own room');

    expect(s.isHost, isTrue);
    expect(s.roomId, '880001');
    expect(s.privacy, 'closed');
    expect(s.hostUid, '5005');
    expect(s.myUid, '5005');
    expect(s.members.map((m) => m.uid), ['5005'], reason: 'he is his own first member');
    expect(s.publishers.map((m) => m.role), [LiveRole.host]);
    expect(s.lastError, isEmpty);
  });

  test('a viewer at a closed door waits, then is let in', () async {
    final host = Side(5006);
    final viewer = Side(6006);
    addTearDown(() async {
      await viewer.room.dispose();
      await host.room.dispose();
      await viewer.socket.close();
      await host.socket.close();
    });

    await host.room.host(roomId: '880002', title: 'closed', privacy: 'closed');
    await until(host.room, (s) => s.phase == LivePhase.joined);

    await viewer.room.join('880002');
    /* live:waiting carries the room alone; live:joined fills in the host and keeps the
       waiting phase, so the screen ends up with both */
    final waiting = await until(
        viewer.room, (s) => s.phase == LivePhase.waiting && s.hostUid.isNotEmpty,
        what: 'the viewer to be waiting at the door with the host named');
    expect(waiting.roomId, '880002');
    expect(waiting.hostUid, '5006');

    /* the host sees him arrive and lets him in */
    await until(host.room, (s) => s.members.any((m) => m.uid == '6006'));
    host.room.approve('6006');

    final joined = await until(viewer.room, (s) => s.phase == LivePhase.joined,
        what: 'the viewer to be let in');
    expect(joined.myRole, LiveRole.viewer);
    expect(joined.members.map((m) => m.uid), containsAll(['5006', '6006']));
  });

  test('a waiting viewer is still waiting after a rejoin, not thrown back to the start', () async {
    final host = Side(5007);
    final viewer = Side(6007);
    addTearDown(() async {
      await viewer.room.dispose();
      await host.room.dispose();
      await viewer.socket.close();
      await host.socket.close();
    });

    await host.room.host(roomId: '880003', title: 'closed', privacy: 'closed');
    await until(host.room, (s) => s.phase == LivePhase.joined);

    await viewer.room.join('880003');
    await until(viewer.room, (s) => s.phase == LivePhase.waiting);

    /* the connection dies at the door */
    await viewer.drop();

    /* after the rejoin the phase must still be waiting: same room, same door */
    final again = await until(
      viewer.room,
      (s) => s.phase == LivePhase.waiting && s.roomId == '880003',
      what: 'the viewer to still be waiting after the rejoin',
    );
    expect(again.phase, LivePhase.waiting);

    /* and the door still opens afterwards */
    host.room.approve('6007');
    await until(viewer.room, (s) => s.phase == LivePhase.joined,
        what: 'the approval to land after the rejoin');
  });

  test('a host who drops gets his room back by rejoining, and nobody is thrown out', () async {
    final host = Side(5008);
    final viewer = Side(6008);
    addTearDown(() async {
      await viewer.room.dispose();
      await host.room.dispose();
      await viewer.socket.close();
      await host.socket.close();
    });

    await host.room.host(roomId: '880004', title: 'open room');
    await until(host.room, (s) => s.phase == LivePhase.joined);

    await viewer.room.join('880004');
    await until(viewer.room, (s) => s.phase == LivePhase.joined);

    /* the host's connection dies; the server holds the room for 30 s */
    await host.drop();
    final back = await until(host.room, (s) => s.phase == LivePhase.joined && s.roomId == '880004',
        what: 'the host to be back in his room');

    expect(back.isHost, isTrue);
    expect(back.hostUid, '5008');
    /* the viewer was never told the room ended: a rejoin, not a re-create */
    expect(viewer.room.state.phase, LivePhase.joined);
    expect(viewer.room.state.endedReason, isEmpty);
  });

  test('removing a guest takes him off the stage and tells him so', () async {
    final host = Side(5009);
    final guest = Side(6009);
    addTearDown(() async {
      await guest.room.dispose();
      await host.room.dispose();
      await guest.socket.close();
      await host.socket.close();
    });

    await host.room.host(roomId: '880005', title: 'open');
    await until(host.room, (s) => s.phase == LivePhase.joined);
    await guest.room.join('880005');
    await until(guest.room, (s) => s.phase == LivePhase.joined);

    host.room.promote('6009', LiveRole.guest);
    final promoted = await until(guest.room, (s) => s.myRole == LiveRole.guest,
        what: 'the guest to be promoted');
    expect(promoted.guestUids, contains('6009'));
    await until(host.room, (s) => s.guestUids.contains('6009'));

    host.room.remove('6009');
    final removed = await until(guest.room, (s) => s.phase == LivePhase.removed,
        what: 'the guest to be removed');
    expect(removed.endedReason, 'removed');

    await until(host.room, (s) => !s.members.any((m) => m.uid == '6009'),
        what: 'the host roster to drop the removed guest');
  });

  test('chat arrives once, history included, and never doubles on a rejoin', () async {
    final host = Side(5010);
    final viewer = Side(6010);
    addTearDown(() async {
      await viewer.room.dispose();
      await host.room.dispose();
      await viewer.socket.close();
      await host.socket.close();
    });

    await host.room.host(roomId: '880006', title: 'open');
    await until(host.room, (s) => s.phase == LivePhase.joined);

    host.room.chat('first line', mid: 'm1');
    await until(host.room, (s) => s.chat.any((l) => l.text == 'first line'));

    await viewer.room.join('880006');
    await until(viewer.room, (s) => s.phase == LivePhase.joined);
    final history = await until(viewer.room, (s) => s.chat.any((l) => l.text == 'first line'),
        what: 'the room history to reach the newcomer');
    expect(history.chat.where((l) => l.text == 'first line').length, 1);

    viewer.room.chat('hello back', mid: 'm2');
    await until(host.room, (s) => s.chat.any((l) => l.text == 'hello back'));

    /* a rejoin brings the last fifty lines again: they must not double up */
    await viewer.drop();
    await until(viewer.room, (s) => s.chat.where((l) => l.text == 'first line').length == 1);
    await Future<void>.delayed(const Duration(milliseconds: 400));
    expect(viewer.room.state.chat.where((l) => l.text == 'first line').length, 1);
  });

  test('the room ending reaches everyone with the reason', () async {
    final host = Side(5011);
    final viewer = Side(6011);
    addTearDown(() async {
      await viewer.room.dispose();
      await host.room.dispose();
      await viewer.socket.close();
      await host.socket.close();
    });

    await host.room.host(roomId: '880007', title: 'open');
    await until(host.room, (s) => s.phase == LivePhase.joined);
    await viewer.room.join('880007');
    await until(viewer.room, (s) => s.phase == LivePhase.joined);

    host.room.end();
    final ended = await until(viewer.room, (s) => s.phase == LivePhase.ended,
        what: 'the viewer to see the room end');
    expect(ended.endedReason, 'host_ended');
  });
}
