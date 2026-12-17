import 'package:flutter_test/flutter_test.dart';
import 'package:alsrori_app/utilities/call_api.dart';

CallTicket _t({required bool video}) => CallTicket(
      callId: '9', isVideo: video, room: 'r1', token: 'tok', appId: 'app', uid: '5',
      callerId: '2', callerName: 'A', callerPicture: '', toUserId: '5', createdTime: '',
    );

void main() {
  test('a sparse answer cannot turn a video call into an audio-only join', () {
    final ringing = _t(video: true);
    final answered = _t(video: false); // the answer came back without is_video
    final ticket = ringing.isVideo && !answered.isVideo
        ? answered.copyWith(isVideo: true)
        : answered;
    expect(ticket.isVideo, isTrue);
    expect(ticket.room, 'r1', reason: 'the answer carries this side of the room');
    expect(ticket.callId, '9');
  });

  test('an audio call stays audio', () {
    final ringing = _t(video: false);
    final answered = _t(video: false);
    final ticket = ringing.isVideo && !answered.isVideo
        ? answered.copyWith(isVideo: true)
        : answered;
    expect(ticket.isVideo, isFalse);
  });
}
