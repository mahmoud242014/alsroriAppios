import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/utilities/live_api.dart';

/// The site spells its live actions with a hyphen. The app asked with an underscore, got a 404, and
/// the door looked like a route the site never built. These are the exact paths and fields, taken
/// from the site worker's answer on 1/1.
void main() {
  late List<(String, Map<String, dynamic>)> sent;

  setUp(() {
    sent = [];
    livePost = (path, body) async {
      sent.add((path, Map<String, dynamic>.from(body)));
      return {
        'statusCode': 200,
        'body': {
          'status': 'success',
          'data': {'state': 'pending'}
        }
      };
    };
  });

  test('asking to enter sends the hyphenated path with the mode and the note', () async {
    final state = await LiveApi.requestAccess('368', mode: 'guest', note: 'بستنى من الصبح');
    expect(sent.single.$1, 'live/request-access');
    expect(sent.single.$2['post_id'], '368');
    expect(sent.single.$2['mode'], 'guest');
    expect(sent.single.$2['note'], 'بستنى من الصبح');
    expect(state, 'pending');
  });

  test('the host decides on the hyphenated path and the site reads a real boolean', () async {
    await LiveApi.decideRequest('368', '228', accept: true, mode: 'viewer');
    expect(sent.single.$1, 'live/decide-request');
    expect(sent.single.$2['user_id'], '228');
    expect(sent.single.$2['accept'], true, reason: 'a string "1" is not the boolean the site reads');
    expect(sent.single.$2['mode'], 'viewer');
  });

  test('changing a member and taking the ask back use the hyphenated paths too', () async {
    await LiveApi.setMode('368', '228', mode: 'guest');
    await LiveApi.cancelRequest('368');
    expect(sent.map((e) => e.$1), ['live/set-mode', 'live/cancel-request']);
  });
}
