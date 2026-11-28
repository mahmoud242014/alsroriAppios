import 'package:flutter_test/flutter_test.dart';
import 'package:alsrori_app/utilities/notification_seen.dart';

void main() {
  test('mark seen reports success only on HTTP 200 and sends the site reset call', () async {
    String? endpoint;
    Map<String, dynamic>? body;
    expect(await markNotificationsSeen((e, b) async {
      endpoint = e;
      body = b;
      return {'statusCode': 200};
    }), true);
    expect(endpoint, 'data/reset');
    expect(body, {'reset': 'notifications'});
    expect(await markNotificationsSeen((e, b) async => {'statusCode': 500}), false);
    expect(await markNotificationsSeen((e, b) async => {'statusCode': 403}), false);
    expect(await markNotificationsSeen((e, b) async => throw Exception('offline')), false);
  });
}
