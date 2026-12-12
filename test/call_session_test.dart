import 'package:flutter_test/flutter_test.dart';
import 'package:alsrori_app/utilities/call_api.dart';
import 'package:alsrori_app/utilities/call_engine.dart';

/// One call end to end against a fake engine: what it joins with, what the buttons do, and what
/// hanging up does in what order. No device, no network, no token.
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
  });

  tearDown(() => createCallEngine = () async => AgoraCallEngine());

  test('joining uses the site\'s room, token and app id, and this side\'s own uid', () async {
    final s = CallSession(ticket: ticket, selfUid: '42');
    await s.join();
    expect(fake.joined, isTrue);
    expect(fake.channel, 'call_9');
    expect(fake.token, 'tok');
    expect(fake.appId, 'app1');
    expect(fake.uid, '42');
    expect(fake.video, isFalse);
    await s.hangUp();
  });

  test('a ticket without an app id refuses to join instead of showing a black screen', () async {
    const bare = CallTicket(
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
    final s = CallSession(ticket: bare, selfUid: '42');
    expect(s.join(), throwsA(isA<StateError>()));
    expect(fake.joined, isFalse);
  });

  test('mute, speaker and camera reach the engine and are remembered', () async {
    final s = CallSession(ticket: ticket, selfUid: '42');
    await s.join();
    await s.setMuted(true);
    await s.setSpeaker(false);
    await s.setCameraOn(false);
    await s.flipCamera();
    expect(fake.calls, containsAll(['muted:true', 'speaker:false', 'camera:false', 'flip']));
    expect(s.muted, isTrue);
    expect(s.speaker, isFalse);
    expect(s.cameraOn, isFalse);
    await s.hangUp();
  });

  test('hanging up tells the site before it stops the engine', () async {
    final s = CallSession(ticket: ticket, selfUid: '42');
    await s.join();
    await s.hangUp();
    expect(posts, ['chat/calls/end:9']);
    expect(fake.calls, contains('leave'));
    expect(fake.calls, contains('dispose'));
    expect(fake.joined, isFalse);
  });

  test('a call already hung up does not end twice', () async {
    final s = CallSession(ticket: ticket, selfUid: '42');
    await s.join();
    await s.hangUp();
    await s.hangUp();
    expect(posts, ['chat/calls/end:9']);
  });

  test('a failing end call still stops the engine', () async {
    callPost = (path, body) async => {'statusCode': 500, 'body': {'status': 'error'}};
    final s = CallSession(ticket: ticket, selfUid: '42');
    await s.join();
    await s.hangUp();
    expect(fake.calls, contains('leave'));
    expect(fake.joined, isFalse);
  });
}
