import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/utilities/functions.dart' hide isTrue;
import 'package:alsrori_app/utilities/push/push_registration.dart';

/// A push id write that fails quietly leaves the site with no device while the phone looks fine,
/// so it is retried and its outcome is recorded where a screen can show it.
void main() {
  setUp(() => pushRegistrationState.value = PushRegistrationState.unknown);

  test('a dropped write is retried and the id still reaches the site', () async {
    var calls = 0;
    final ok = await sendPushIdToSite('dev-1', backoff: const [], post: (id) async {
      calls++;
      expect(id, 'dev-1');
      if (calls < 3) throw Exception('network');
      return {'statusCode': 200};
    });
    expect(ok, isTrue);
    expect(calls, 3);
    expect(pushRegistrationState.value, PushRegistrationState.sent);
  });

  test('a refusal is retried too, and reported once every attempt failed', () async {
    var calls = 0;
    final ok = await sendPushIdToSite('dev-1', backoff: const [], post: (id) async {
      calls++;
      return {'statusCode': 500};
    });
    expect(ok, isFalse);
    expect(calls, pushIdWriteAttempts);
    expect(pushRegistrationState.value, PushRegistrationState.failed);
  });

  test('a first-time success asks once', () async {
    var calls = 0;
    final ok = await sendPushIdToSite('dev-1', backoff: const [], post: (id) async {
      calls++;
      return {'statusCode': 200};
    });
    expect(ok, isTrue);
    expect(calls, 1);
    expect(pushRegistrationState.value, PushRegistrationState.sent);
  });
}
