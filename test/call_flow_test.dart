import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:alsrori_app/screens/conversation/call_flow_screen.dart';
import 'package:alsrori_app/utilities/call_api.dart';
import 'package:alsrori_app/utilities/call_engine.dart';
import 'package:alsrori_app/utilities/call_switch.dart';

/// What happens when a call cannot start: the site's own refusal is shown to the person who tapped,
/// in the site's words, instead of a spinner that never connects.
void main() {
  tearDown(() {
    callPost = (path, body) async => {'statusCode': 404};
    callGet = (path, query) async => {'statusCode': 404};
    createCallEngine = () async => AgoraCallEngine();
  });

  testWidgets('caller_busy is shown as the site worded it', (t) async {
    callPost = (path, body) async => {
          'statusCode': 200,
          'body': {'status': 'error', 'code': 'caller_busy', 'message': 'This person is on another call'},
        };
    await t.pumpWidget(const MaterialApp(
      home: CallFlowScreen(
        peerName: 'Sam',
        peerAvatar: '',
        video: false,
        selfUid: '7',
        peerUserId: '42',
      ),
    ));
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    expect(find.byKey(const Key('call_error')), findsOneWidget);
    expect(find.text('This person is on another call'), findsOneWidget);
  });

  testWidgets('a balance refusal keeps the recharge wording', (t) async {
    callPost = (path, body) async => {
          'statusCode': 200,
          'body': {'status': 'error', 'code': 'insufficient_balance', 'message': 'Recharge your wallet to call this user'},
        };
    await t.pumpWidget(const MaterialApp(
      home: CallFlowScreen(
        peerName: 'Sam',
        peerAvatar: '',
        video: true,
        selfUid: '7',
        peerUserId: '42',
      ),
    ));
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    expect(find.text('Recharge your wallet to call this user'), findsOneWidget);
  });

  testWidgets('a call the site created without an app id says so instead of pretending to connect', (t) async {
    const ticket = CallTicket(
      callId: '9',
      isVideo: false,
      room: 'call_9',
      token: 'tok',
      appId: '',
      uid: '501',
      callerId: '7',
      callerName: 'Sam',
      callerPicture: '',
      toUserId: '42',
      createdTime: '',
    );
    await t.pumpWidget(const MaterialApp(
      home: CallFlowScreen(
        peerName: 'Sam',
        peerAvatar: '',
        video: false,
        selfUid: '7',
        ticket: ticket,
      ),
    ));
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    expect(find.byKey(const Key('call_error')), findsOneWidget);
  });

  testWidgets('the peer arriving draws the remote view with no other event to trigger it', (t) async {
    /* this case drives the injected engine, so it pins the Agora rule the app used to ship: the
       switch decides which engine a real build builds, not which engine a test injects */
    socketCallsEnabled = false;
    addTearDown(() => socketCallsEnabled = true);
    /* The bug this covers: the screen rebuilt when the site said answered and never again, so the
       peer's video stayed a placeholder for the whole call. */
    final fake = FakeCallEngine();
    createCallEngine = () async => fake;
    callPost = (path, body) async => {
          'statusCode': 200,
          'body': {
            'status': 'success',
            'data': {
              'call': {
                'call_id': '9',
                'type': 'video',
                'room': 'call_9',
                'token': 'tok',
                'app_id': 'app1',
                'uid': '7',
              }
            }
          },
        };
    callGet = (path, query) async => {
          'statusCode': 200,
          'body': {
            'status': 'success',
            'data': {'state': 'answered'},
          },
        };

    await t.pumpWidget(const MaterialApp(
      home: CallFlowScreen(peerName: 'Sam', peerAvatar: '', video: true, selfUid: '7', peerUserId: '42'),
    ));
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    await t.pump(const Duration(seconds: 3)); /* the status poll marks the call connected */
    await t.pump();

    expect(find.byKey(const Key('call_remote')), findsOneWidget);
    expect(find.byKey(const Key('fake-remote')), findsNothing);

    fake.arrive(); /* the peer joins the room: nothing else tells the screen */
    await t.pump();
    expect(find.byKey(const Key('fake-remote')), findsOneWidget);

    await t.tap(find.byKey(const Key('call_end')));
    await t.pump();
    await t.pump(const Duration(seconds: 2));
  });

  testWidgets('a back navigation from a live call ends it instead of leaving it running', (t) async {
    final posts = <String>[];
    callPost = (path, body) async {
      posts.add(path);
      return {'statusCode': 200, 'body': {'status': 'success'}};
    };
    const ticket = CallTicket(
      callId: '9',
      isVideo: false,
      room: 'call_9',
      token: 'tok',
      appId: 'app1',
      uid: '501',
      callerId: '7',
      callerName: 'Sam',
      callerPicture: '',
      toUserId: '42',
      createdTime: '',
    );
    await t.pumpWidget(const MaterialApp(
      home: CallFlowScreen(
        peerName: 'Sam',
        peerAvatar: '',
        video: false,
        selfUid: '42',
        ticket: ticket,
      ),
    ));
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    /* the system back gesture, not the end button */
    await t.binding.handlePopRoute();
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    expect(posts, contains('chat/calls/end'));
    /* let the closing delay run out so no timer is left behind */
    await t.pump(const Duration(seconds: 1));
    await t.pump(const Duration(milliseconds: 100));
  });
}
