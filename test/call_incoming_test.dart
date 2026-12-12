import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:alsrori_app/screens/conversation/call_flow_screen.dart';
import 'package:alsrori_app/screens/conversation/call_screen.dart';
import 'package:alsrori_app/utilities/call_api.dart';
import 'package:alsrori_app/utilities/call_engine.dart';

/// The other phone's side: it rings, nothing joins until he accepts, accepting uses the room the
/// site answers with, and declining tells the site so the caller stops ringing.
void main() {
  late FakeCallEngine fake;
  late List<Map<String, dynamic>> posts;

  const ring = CallTicket(
    callId: '9',
    isVideo: false,
    room: 'call_9',
    token: 'caller-tok',
    appId: 'app1',
    uid: '',
    callerId: '7',
    callerName: 'Sam',
    callerPicture: '',
    toUserId: '42',
    createdTime: '',
  );

  setUp(() {
    fake = FakeCallEngine();
    createCallEngine = () async => fake;
    posts = [];
    callPost = (path, body) async {
      posts.add({'path': path, 'body': body});
      if (path == 'chat/calls/answer') {
        return {
          'statusCode': 200,
          'body': {
            'status': 'success',
            'data': {
              'call': {
                'call_id': '9',
                'room': 'call_9',
                'token': 'callee-tok',
                'app_id': 'app1',
                'type': 'audio',
              }
            }
          }
        };
      }
      return {'statusCode': 200, 'body': {'status': 'success'}};
    };
  });

  tearDown(() => createCallEngine = () async => AgoraCallEngine());

  Future<void> pump(WidgetTester t) async {
    await t.pumpWidget(const MaterialApp(
      home: CallFlowScreen(
        peerName: 'Sam',
        peerAvatar: '',
        video: false,
        selfUid: '42',
        ticket: ring,
        incoming: true,
      ),
    ));
    await t.pump();
  }

  testWidgets('an incoming call rings and does not join before he accepts', (t) async {
    await pump(t);
    expect(find.byType(CallScreen), findsOneWidget);
    expect(fake.joined, isFalse, reason: 'nothing joins until the call is answered');
    expect(posts, isEmpty, reason: 'ringing sends nothing to the site by itself');
  });

  testWidgets('accepting answers with the call id and joins with the callee token', (t) async {
    await pump(t);
    final accept = find.byKey(const ValueKey('call_accept'));
    expect(accept, findsOneWidget);
    await t.tap(accept);
    await t.pump();
    await t.pump(const Duration(milliseconds: 50));
    expect(posts.any((p) => p['path'] == 'chat/calls/answer'), isTrue);
    expect(fake.joined, isTrue);
    expect(fake.token, 'callee-tok');
    expect(fake.channel, 'call_9');
    /* hang up so the session's heartbeat timer stops with the test */
    await t.tap(find.byKey(const ValueKey('call_end')));
    await t.pump();
    await t.pump(const Duration(seconds: 2));
  });

  testWidgets('declining tells the site and closes without joining', (t) async {
    await pump(t);
    await t.tap(find.byKey(const ValueKey('call_decline')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 50));
    expect(posts.any((p) => p['path'] == 'chat/calls/decline'), isTrue);
    expect(fake.joined, isFalse);
  });
}
