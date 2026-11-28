/// Marks all notifications seen the way the site does (POST data/reset with
/// reset=notifications: sets seen=1 and the badge counter to 0). Returns true
/// only on a successful (HTTP 200) response, so callers clear the badge and
/// the unread state only when the server actually did.
Future<bool> markNotificationsSeen(Future<Map<String, dynamic>> Function(String endpoint, Map<String, dynamic> body) post) async {
  try {
    final r = await post('data/reset', {'reset': 'notifications'});
    return r['statusCode'] == 200;
  } catch (_) {
    return false;
  }
}
