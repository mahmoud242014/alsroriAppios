import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/utilities/call_diag.dart';

void main() {
  late List<(String, Map<String, dynamic>)> sent;

  setUp(() {
    sent = [];
    callDiagSend = (path, body) async => sent.add((path, body));
  });
  tearDown(() => callDiagSend = (p, b) async {});

  test('every step goes to the site route with the event name it takes', () {
    for (final e in CallDiagEvent.values) {
      callDiag(e, callId: '325');
    }
    expect(sent.map((s) => s.$2['ev']).toList(),
        ['received', 'answered', 'token', 'join_ok', 'join_fail', 'peers', 'conn', 'leave']);
    expect(sent.every((s) => s.$1 == 'chat/calls/diag'), isTrue);
  });

  test('a token line carries its role, room, uid and length', () {
    callDiag(CallDiagEvent.token,
        callId: '325', role: 'publisher', room: '334a7d38-1', uid: '26', tokenLen: 139);
    final body = sent.single.$2;
    expect(body['role'], 'publisher');
    expect(body['room'], '334a7d38-1');
    expect(body['uid'], '26');
    expect(body['token_len'], '139');
    expect(body['transport'], 'agora');
  });

  test('a failure carries the agora code and a clean reason', () {
    /* the site keeps letters, digits, dot, underscore, colon, dash and space: `=` never survives,
       so the source of the token is written as `from:answer` */
    callDiag(CallDiagEvent.joinFail, code: '109', reason: 'from:answer token expired');
    expect(sent.single.$2['code'], '109');
    expect(sent.single.$2['reason'], 'from:answer token expired');
  });

  test('a reason the site cannot keep is stripped, never sent as empty noise', () {
    expect(callDiagClean('تعذر الاتصال'), '');
    expect(callDiagClean('join failed: room mismatch (code 17)'),
        'join failed: room mismatch  code 17');
    expect(callDiagClean('x' * 200).length, 160);
  });

  test('the role is read out of the token itself, not assumed', () {
    String seg(Object json) => base64Url.encode('$json'.codeUnits).replaceAll('=', '');
    /* an Agora token carries a JSON payload per segment; the role sits inside it */
    final attendee = 'x.${seg({'service': {'privilege': {}, 'role': 'attendee'}})}.sig';
    final publisher = 'x.${seg({'service': {'role': 'publisher'}})}.sig';
    expect(tokenRole(attendee), 'attendee');
    expect(tokenRole(publisher), 'publisher');
    expect(tokenRole(''), '');
    expect(tokenRole('not-a-token'), '');
  });

  test('a failed send never throws at the call', () async {
    callDiagSend = (p, b) async => throw Exception('offline');
    expect(() => callDiag(CallDiagEvent.leave, callId: '325'), returnsNormally);
  });
}
