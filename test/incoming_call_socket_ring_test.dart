import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/screens/conversation/call_flow_screen.dart';
import 'package:alsrori_app/screens/conversation/incoming_call_watcher.dart';
import 'package:alsrori_app/utilities/call_api.dart';
import 'package:alsrori_app/utilities/call_engine.dart';
import 'package:alsrori_app/utilities/chat_socket.dart';
import 'package:alsrori_app/utilities/live_socket.dart';
import 'package:alsrori_app/utilities/push/call_push.dart' show callRingOpen;

/// The other phone's side, on the socket: the server sends `call` with `action: offer` to every
/// socket of the person being called, and that offer is what rings. The poll is the fallback and
/// must not be what draws the screen.
class FakeTransport implements LiveSocketTransport {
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
  Future<void> close() async {}

  void push(Map<String, dynamic> msg) => _in.add(msg);
}

void main() {
  late FakeTransport transport;
  late List<String> asked;
  late bool ringingRowExists;

  setUp(() {
    transport = FakeTransport();
    asked = [];
    ringingRowExists = false;
    /* the screen's own engine is not what this test is about: it must not open a real peer
       connection while the test is checking that a ring arrived */
    createCallEngine = () async => FakeCallEngine();
    callGet = (path, query) async {
      asked.add(path);
      return {
        'statusCode': 200,
        'body': {
          'status': 'success',
          'data': {
            'calls': ringingRowExists
                ? [
                    {
                      'call_id': '9201',
                      'caller_id': '1',
                      'caller_name': 'Mahmoud',
                      'type': 'video',
                      'room': 'call_9201',
                      'token': 'caller-tok',
                      'app_id': 'app1',
                    }
                  ]
                : <Map<String, dynamic>>[],
          }
        }
      };
    };
  });

  tearDown(() {
    chatPush = null;
    createCallEngine = () async => AgoraCallEngine();
  });

  Future<void> open(WidgetTester tester) async {
    final socket = LiveSocket(
      tokenFetcher: ({String? room}) async =>
          LiveToken(token: 'tok', uid: '26', expiresIn: 3600),
      transportFactory: () => transport,
    );
    await socket.connect();
    chatPush = ChatSocket(socket: socket, ownsSocket: false);
    await tester.pumpWidget(const MaterialApp(
      home: IncomingCallWatcher(
        selfUid: '26',
        interval: Duration(minutes: 30),
        child: Text('shell'),
      ),
    ));
    await tester.pump();
  }

  /// Leave nothing running: the socket's ping and hello timers are still alive at the end of a
  /// widget test, and the framework fails the test for them.
  Future<void> shut(WidgetTester tester) async {
    final socket = chatPush?.socket;
    unawaited(socket?.close() ?? Future<void>.value());
    chatPush = null;
    /* tearing the tree down ends the screen without its own close running, so the flag that keeps
       two rings from stacking is cleared here as well */
    callRingOpen = false;
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  }

  testWidgets('an offer on the socket rings without waiting for the poll', (tester) async {
    await open(tester);
    /* the poll ran once at start and found nothing: the ringing rows are empty on purpose, so a
       screen that appears from here can only have come from the socket */
    expect(find.byType(CallFlowScreen), findsNothing);

    /* the row the site keeps is written the moment the caller taps call, so it is there for the
       screen to read; the poll already ran before this and saw nothing */
    ringingRowExists = true;
    transport.push({
      'type': 'call',
      'from': 1,
      'from_sid': 'bzgpmask',
      'to': 26,
      'action': 'offer',
      'sdp': 'v=0',
      'ice': null,
      'callId': '9201',
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.byType(CallFlowScreen), findsOneWidget);
    final screen = tester.widget<CallFlowScreen>(find.byType(CallFlowScreen));
    expect(screen.ticket?.callId, '9201');
    expect(screen.incoming, isTrue);
    /* the offer carries the caller's uid, so the ring can be drawn even when the site's row is not
       readable yet */
    expect(screen.ticket?.callerId, '1');
    expect(asked, contains('chat/calls/ringing'));
    await shut(tester);
  });

  testWidgets('an answer or an ice event does not ring', (tester) async {
    await open(tester);

    transport.push({
      'type': 'call',
      'from': 1,
      'to': 26,
      'action': 'answer',
      'sdp': 'v=0',
      'callId': '9201',
    });
    transport.push({
      'type': 'call',
      'from': 1,
      'to': 26,
      'action': 'ice',
      'ice': {'candidate': 'candidate:1 1 udp 1 10.0.0.1 5000 typ host'},
      'callId': '9201',
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.byType(CallFlowScreen), findsNothing);
    await shut(tester);
  });

  testWidgets('the same offer twice rings once', (tester) async {
    await open(tester);

    ringingRowExists = true;
    final offer = <String, dynamic>{
      'type': 'call',
      'from': 1,
      'to': 26,
      'action': 'offer',
      'sdp': 'v=0',
      'callId': '9201',
    };
    transport.push(offer);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(CallFlowScreen), findsOneWidget);

    /* the caller's side re-sends the offer when a socket joins: the second one must not stack a
       second screen on top of the first */
    transport.push(offer);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(CallFlowScreen), findsOneWidget);
    await shut(tester);
  });
}
