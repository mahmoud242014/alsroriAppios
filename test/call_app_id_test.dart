import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/utilities/call_api.dart';
import 'package:alsrori_app/utilities/call_diag.dart';
import 'package:alsrori_app/utilities/call_engine.dart';

/* The defect this guards: two phones joined the same room name, both reported success, and both
   sat at peers=0. Two Agora projects with the same room name do exactly that, and the app id is the
   only thing that can differ. The panel and the site's log now carry both ids in full, and the call
   always initializes with the one the token was minted for. */
void main() {
  const ticketApp = '0123456789abcdef0123456789abcdef';
  const otherApp = '0123456789abcdef0123456789abcdee';

  test('the ticket keeps every app id the answer carried, and takes the preferred one', () {
    final t = CallTicket.from({
      'call_id': '330',
      'room': 'r',
      'token': 'tk',
      'uid': '1',
      'app_id': ticketApp,
      'agora_app_id': otherApp,
    });
    expect(t.appId, ticketApp);
    expect(t.appIdSources['app_id'], ticketApp);
    expect(t.appIdSources['agora_app_id'], otherApp);
  });

  test('a ticket whose only app id is under another key still joins', () {
    final t = CallTicket.from({'call_id': '330', 'agora_app_id': ticketApp});
    expect(t.appId, ticketApp);
    expect(t.appIdSources.keys, ['agora_app_id']);
  });

  test('a null app_id next to a real one does not empty the call', () {
    final t = CallTicket.from({'call_id': '330', 'app_id': null, 'appId': ticketApp});
    expect(t.appId, ticketApp);
    expect(t.appIdSources.length, 1);
  });

  test('the call initializes with the ticket app id, never with another', () {
    expect(callInitAppId(ticketApp, otherApp), ticketApp);
    expect(callInitAppId('', otherApp), otherApp);
    expect(callInitAppId('  ', otherApp), otherApp);
    expect(callInitAppId(' $ticketApp ', ticketApp), ticketApp);
  });

  test('the panel carries both app ids in full and says whether they match', () {
    final e = AgoraCallEngine();
    e.debugAppIds(ticketApp, ticketApp);
    expect(e.diagnostics, contains('ticket_app=$ticketApp'));
    expect(e.diagnostics, contains('init_app=$ticketApp'));
    expect(e.diagnostics, contains('app_match=yes'));

    e.debugAppIds(ticketApp, otherApp);
    expect(e.diagnostics, contains('ticket_app=$ticketApp'));
    expect(e.diagnostics, contains('init_app=$otherApp'));
    expect(e.diagnostics, contains('app_match=NO'));
  });

  test('a probe that finds nobody says peers=0 instead of saying nothing', () async {
    final sent = <Map<String, dynamic>>[];
    callDiagSend = (path, body) async => sent.add(body);
    addTearDown(() => callDiagSend = (p, b) async {});

    callDiag(CallDiagEvent.peers,
        callId: '330',
        room: 'r',
        uid: '1',
        peers: 0,
        conn: 'connected',
        channel: 'r',
        appId: ticketApp,
        ticketApp: ticketApp,
        initApp: ticketApp,
        reason: 'probe:2s');
    final body = sent.single;
    expect(body['peers'], '0');
    expect(body['conn'], 'connected');
    expect(body['channel'], 'r');
    expect(body['app_id'], ticketApp);
    expect(body['ticket_app'], ticketApp);
    expect(body['init_app'], ticketApp);
    expect(body['reason'], 'probe:2s');
  });
}
