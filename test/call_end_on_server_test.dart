import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:alsrori_app/screens/conversation/call_flow_screen.dart';
import 'package:alsrori_app/utilities/call_api.dart';
import 'package:alsrori_app/utilities/call_engine.dart';

/// Ending a call has to reach the server, not only this screen: the site's row is what the other
/// side polls. These cover the two ways out that used to close the screen alone.
void main() {
  late FakeCallEngine fake;
  late List<String> posts;

  const ticket = CallTicket(
    callId: '9',
    isVideo: false,
    room: 'call_9',
    token: 'tok',
    appId: 'app1',
    uid: '',
    callerId: '7',
    callerName: 'Sam',
    callerPicture: '',
    toUserId: '42',
    createdTime: '1700',
  );

  setUp(() {
    fake = FakeCallEngine();
    createCallEngine = () async => fake;
    posts = [];
    callPost = (path, body) async {
      posts.add('$path:${body['call_id']}');
      return {'statusCode': 200, 'body': {'status': 'success'}};
    };
    callGet = (path, query) async => {
          'statusCode': 200,
          'body': {'status': 'success', 'data': <String, dynamic>{}},
        };
  });

  tearDown(() {
    callPost = (path, body) async => {'statusCode': 404};
    callGet = (path, query) async => {'statusCode': 404};
    createCallEngine = () async => AgoraCallEngine();
  });

  testWidgets('the app going to the background ends the call on the server', (t) async {
    await t.pumpWidget(const MaterialApp(
      home: CallFlowScreen(
        peerName: 'Sam',
        peerAvatar: '',
        video: false,
        selfUid: '42',
        ticket: ticket,
        peerUserId: '7',
      ),
    ));
    await t.pump();
    await t.pump(const Duration(milliseconds: 50));
    expect(fake.joined, isTrue, reason: 'the call is up before it is backgrounded');
    expect(posts, isEmpty);

    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await t.pump();
    expect(posts, isEmpty, reason: 'inactive is a banner or a dialog, not leaving the call');

    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await t.pump();
    await t.pump(const Duration(milliseconds: 50));
    expect(posts, ['chat/calls/end:9']);
    expect(fake.calls, contains('leave'));
  });

  testWidgets('backing out of a ring declines it, so the caller stops ringing', (t) async {
    await t.pumpWidget(const MaterialApp(
      home: CallFlowScreen(
        peerName: 'Sam',
        peerAvatar: '',
        video: false,
        selfUid: '42',
        ticket: ticket,
        incoming: true,
      ),
    ));
    await t.pump();
    await t.pump(const Duration(milliseconds: 50));
    expect(fake.joined, isFalse, reason: 'nothing joins before he accepts');

    // the system back gesture: what the navigator asks the screen before it pops
    final nav = t.state<NavigatorState>(find.byType(Navigator).first);
    await nav.maybePop();
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
    expect(posts, ['chat/calls/decline:9']);
  });

  testWidgets('a ring the system removes still declines it', (t) async {
    await t.pumpWidget(const MaterialApp(
      home: CallFlowScreen(
        peerName: 'Sam',
        peerAvatar: '',
        video: true,
        selfUid: '42',
        ticket: ticket,
        incoming: true,
      ),
    ));
    await t.pump();
    await t.pump(const Duration(milliseconds: 50));

    // the route goes away without the decline button or a back gesture
    await t.pumpWidget(const MaterialApp(home: Scaffold(body: SizedBox())));
    await t.pump();
    await t.pump(const Duration(milliseconds: 50));
    expect(posts, ['chat/calls/decline:9']);
  });
}
