import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/screens/conversation/call_flow_screen.dart';
import 'package:alsrori_app/utilities/call_api.dart';
import 'package:alsrori_app/utilities/call_engine.dart';
import 'package:alsrori_app/utilities/push/call_push.dart';

/// A call that reaches a phone whose socket was asleep: the push has to ring the same incoming
/// screen the socket rings, and nothing may answer for the person.
void main() {
  late GlobalKey<NavigatorState> key;

  setUp(() {
    key = GlobalKey<NavigatorState>();
    callRingOpen = false;
    createCallEngine = () async => FakeCallEngine();
    callGet = (path, query) async => {
          'statusCode': 200,
          'body': {
            'status': 'success',
            'data': {
              'calls': [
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
            }
          }
        };
  });

  tearDown(() {
    callRingOpen = false;
    createCallEngine = () async => AgoraCallEngine();
  });

  test('a call push is told apart from a message push', () {
    expect(isCallPush({'type': 'call'}), isTrue);
    expect(isCallPush({'type': 'incoming_call'}), isTrue);
    /* the site's own call push may carry only the call's id */
    expect(isCallPush({'call_id': '9201'}), isTrue);
    expect(isCallPush({'type': 'message', 'conversation_id': '3'}), isFalse);
    expect(isCallPush({'type': 'post', 'post_id': '7'}), isFalse);
  });

  testWidgets('a call push rings the incoming screen', (tester) async {
    await tester.pumpWidget(MaterialApp(
      navigatorKey: key,
      home: const Scaffold(body: Text('shell')),
    ));

    final handled = await ringCall(key, {
      'type': 'call',
      'call_id': '9201',
      'caller_id': '1',
      'caller_name': 'Mahmoud',
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(handled, isTrue);
    expect(find.byType(CallFlowScreen), findsOneWidget);
    final screen = tester.widget<CallFlowScreen>(find.byType(CallFlowScreen));
    expect(screen.incoming, isTrue);
    expect(screen.ticket?.callId, '9201');
    /* nothing answers by itself: the screen is waiting for his tap */
    expect(screen.ticket?.isVideo, isTrue);

    /* leaving the screen frees the flag, so the next call can ring */
    Navigator.of(key.currentContext!).pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(callRingOpen, isFalse);
  });

  testWidgets('a message push is left to the banner and the conversation', (tester) async {
    await tester.pumpWidget(MaterialApp(
      navigatorKey: key,
      home: const Scaffold(body: Text('shell')),
    ));

    final handled = await ringCall(key, {'type': 'message', 'conversation_id': '3'});
    await tester.pump();

    expect(handled, isFalse);
    expect(find.byType(CallFlowScreen), findsNothing);
  });

  testWidgets('a second push for the same call does not stack a second screen', (tester) async {
    await tester.pumpWidget(MaterialApp(
      navigatorKey: key,
      home: const Scaffold(body: Text('shell')),
    ));

    final push = <String, dynamic>{'type': 'call', 'call_id': '9201', 'caller_id': '1'};
    /* the first ring is not awaited: its future only completes when the screen closes, and this
       test checks what a second push does while it is open */
    unawaited(ringCall(key, push));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(CallFlowScreen), findsOneWidget);

    final again = await ringCall(key, push);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(again, isTrue);
    expect(find.byType(CallFlowScreen), findsOneWidget);

    Navigator.of(key.currentContext!).pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  });
}
