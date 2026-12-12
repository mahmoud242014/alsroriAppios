import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:alsrori_app/screens/conversation/call_flow_screen.dart';
import 'package:alsrori_app/utilities/call_api.dart';

/// What happens when a call cannot start: the site's own refusal is shown to the person who tapped,
/// in the site's words, instead of a spinner that never connects.
void main() {
  tearDown(() {
    callPost = (path, body) async => {'statusCode': 404};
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
      uid: '',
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
}
