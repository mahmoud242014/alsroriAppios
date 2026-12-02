import 'dart:math';

import 'functions.dart';

/// One billing event id per display or tap. The site wants 8-64 chars of A-Za-z0-9_- and
/// answers a repeat with charged:false reason "duplicate"; if its dedupe store is down it
/// charges nothing. So an id is generated once per display or tap, sent with every attempt
/// of that same event, and never regenerated for a retry or reused for another event.
String newAdEventId([Random? rng]) {
  const chars = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_-';
  final r = rng ?? Random.secure();
  return List.generate(24, (_) => chars[r.nextInt(chars.length)]).join();
}

/// POST feed/ads/impression {campaign_id, placement, event_id}. Replaceable in tests.
Future<Map<String, dynamic>> Function(Map<String, dynamic> body) adImpressionSender =
    (body) => sendAPIRequest('feed/ads/impression', method: 'POST', body: body);

/// POST feed/ads/click {campaign_id, event_id}. Replaceable in tests.
Future<Map<String, dynamic>> Function(Map<String, dynamic> body) adClickSender =
    (body) => sendAPIRequest('feed/ads/click', method: 'POST', body: body);

/* Fire and forget: the screen never waits on billing. A refusal (charged:false) or a
   network failure changes nothing the viewer sees, and the event id is not regenerated. */
Future<void> billAdImpression({required String campaignId, required String placement, required String eventId}) async {
  try {
    await adImpressionSender({'campaign_id': campaignId, 'placement': placement, 'event_id': eventId});
  } catch (_) {}
}

Future<void> billAdClick({required String campaignId, required String eventId}) async {
  try {
    await adClickSender({'campaign_id': campaignId, 'event_id': eventId});
  } catch (_) {}
}
