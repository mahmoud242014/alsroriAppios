import 'package:flutter_test/flutter_test.dart';
import 'package:alsrori_app/utilities/call_api.dart';

/// The calls data layer: what the site's answers mean, and which refusals a screen has to be able
/// to tell apart. No engine, no device: every request goes through the seams.
void main() {
  Map<String, dynamic> ok(Map<String, dynamic> data) =>
      {'statusCode': 200, 'body': {'status': 'success', 'data': data}};

  setUp(() {
    callGet = (path, query) async => {'statusCode': 404};
    callPost = (path, body) async => {'statusCode': 404};
  });

  test('a created call carries the room, the token and who is calling', () async {
    callPost = (path, body) async {
      expect(path, 'chat/calls/create');
      expect(body['type'], 'audio');
      expect(body['user_id'], '42');
      return ok({
        'state': 'ringing',
        'call': {
          'call_id': '9',
          'type': 'audio',
          'is_video': false,
          'room': 'call_9',
          'token': 'tok',
          'app_id': 'app1',
          'caller_id': '7',
          'caller_name': 'Sam',
          'to_user_id': '42',
          'created_time': '1700',
        },
      });
    };
    final t = await createCall(userId: '42', video: false, uidFallback: '7');
    expect(t!.callId, '9');
    expect(t.room, 'call_9');
    expect(t.isVideo, isFalse);
    expect(t.appId, 'app1');
    expect(t.uid, '7');
    expect(t.callerName, 'Sam');
    expect(t.isUsable, isTrue);
  });

  test('a video call is recognised from type when is_video is absent', () async {
    callPost = (path, body) async => ok({
          'call': {'call_id': '9', 'type': 'video', 'room': 'r', 'token': 't', 'app_id': 'a'},
        });
    final t = await createCall(userId: '42', video: true);
    expect(t!.isVideo, isTrue);
  });

  test('a call row without an app id is not usable, and says so instead of connecting blind', () async {
    callPost = (path, body) async => ok({
          'call': {'call_id': '9', 'type': 'audio', 'room': 'r', 'token': 't'},
        });
    final t = await createCall(userId: '42', video: false);
    expect(t!.callId, '9');
    expect(t.isUsable, isFalse);
  });

  test('caller_busy arrives as a refusal with the site code kept', () async {
    callPost = (path, body) async => {
          'statusCode': 200,
          'body': {'status': 'error', 'code': 'caller_busy', 'message': 'Busy'},
        };
    expect(
      () => createCall(userId: '42', video: false),
      throwsA(isA<CallRefused>().having((e) => e.code, 'code', 'caller_busy')),
    );
  });

  test('a balance refusal keeps the site\'s own wording', () async {
    callPost = (path, body) async => {
          'statusCode': 200,
          'body': {'status': 'error', 'code': 'insufficient_balance', 'message': 'Recharge to call this user'},
        };
    try {
      await createCall(userId: '42', video: true);
      fail('expected a refusal');
    } on CallRefused catch (e) {
      expect(e.message, 'Recharge to call this user');
    }
  });

  test('answering returns the callee\'s own room and token', () async {
    callPost = (path, body) async {
      expect(path, 'chat/calls/answer');
      expect(body['call_id'], '9');
      return ok({
        'call': {'call_id': '9', 'room': 'call_9', 'token': 'callee-tok', 'app_id': 'app1'},
      });
    };
    final t = await answerCall('9', uidFallback: '42');
    expect(t!.token, 'callee-tok');
    expect(t.uid, '42');
  });

  test('ringing returns only real call rows', () async {
    callGet = (path, query) async {
      expect(path, 'chat/calls/ringing');
      return ok({
        'calls': [
          {'call_id': '9', 'room': 'r', 'token': 't', 'app_id': 'a', 'is_video': true},
          {'room': 'no-id'},
        ],
      });
    };
    final list = await ringingCalls();
    expect(list.length, 1);
    expect(list.single.isVideo, isTrue);
  });

  test('status tells an answered call apart from one that ended', () async {
    callGet = (path, query) async => ok({'state': 'answered', 'call': {'call_id': '9', 'room': 'r'}});
    final s = await callStatus('9');
    expect(s.isAnswered, isTrue);
    expect(s.isOver, isFalse);

    callGet = (path, query) async => ok({'state': 'declined'});
    final d = await callStatus('9');
    expect(d.isOver, isTrue);
    expect(d.call, isNull);
  });

  test('end and heartbeat report the site\'s own success', () async {
    callPost = (path, body) async {
      expect(body['call_id'], '9');
      return {'statusCode': 200, 'body': {'status': 'success'}};
    };
    expect(await endCall('9'), isTrue);
    expect(await callHeartbeat('9'), isTrue);
    expect(await declineCall('9'), isTrue);
  });
}
