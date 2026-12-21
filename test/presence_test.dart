import 'package:flutter_test/flutter_test.dart';
import 'package:alsrori_app/utilities/presence.dart';

void main() {
  final now = DateTime(2026, 12, 16, 12, 0, 0);
  String srv(DateTime local) =>
      local.toUtc().toIso8601String().substring(0, 19).replaceFirst('T', ' ');

  test('recent activity on an active account is online', () {
    final seen = srv(now.subtract(const Duration(seconds: 30)));
    expect(isOnlineNow({'user_last_seen': seen}, now: now), isTrue);
  });

  test('activity older than the window is not online', () {
    final seen = srv(now.subtract(const Duration(minutes: 11)));
    expect(isOnlineNow({'user_last_seen': seen}, now: now), isFalse);
  });

  test('a closed account is never online, however fresh its last seen', () {
    final seen = srv(now.subtract(const Duration(seconds: 30)));
    for (final m in <Map>[
      {'user_last_seen': seen, 'user_status': 'closed'},
      {'user_last_seen': seen, 'user_status': 'deactivated'},
      {'user_last_seen': seen, 'user_is_active': '0'},
      {'user_last_seen': seen, 'user_deleted': 1},
    ]) {
      expect(isOnlineNow(m, now: now), isFalse, reason: '$m');
    }
  });

  test('the site flag is the answer, both ways', () {
    final fresh = srv(now.subtract(const Duration(seconds: 30)));
    expect(isOnlineNow({'user_last_seen': fresh, 'user_is_online': '0'}, now: now), isFalse);
    expect(isOnlineNow({'user_last_seen': fresh, 'user_is_online': 0}, now: now), isFalse);
    // the flag wins even when the last seen would have said otherwise: the site owns presence now
    expect(isOnlineNow({'user_is_online': '1'}, now: now), isTrue);
    expect(isOnlineNow({'user_is_online': 1}, now: now), isTrue);
    // 1 is not taken on trust: a closed account is offline whatever the flag says
    expect(isOnlineNow({'user_is_online': '1', 'user_status': 'deactivated'}, now: now), isFalse);
    expect(isOnlineNow({'user_is_online': 1, 'user_is_active': '0'}, now: now), isFalse);
    expect(isOnlineNow({'user_is_online': '0', 'user_status': 'deactivated'}, now: now), isFalse);
    expect(
        isOnlineNow(
            {'user_is_online': '1', 'user_last_seen': srv(now.subtract(const Duration(hours: 9)))},
            now: now),
        isTrue);
  });

  test('a payload without the field still falls back to the last activity', () {
    // contacts, blocked users, reactions and call rows carry no flag
    expect(isOnlineNow({'user_last_seen': srv(now.subtract(const Duration(seconds: 30)))}, now: now),
        isTrue);
    expect(isOnlineNow({'user_is_online': ''}, now: now), isFalse,
        reason: 'an empty field is not a flag, and there is no last seen to fall back on');
  });

  test('a last seen far in the future is not evidence', () {
    expect(isOnlineNow({'user_last_seen': srv(now.add(const Duration(hours: 5)))}, now: now),
        isFalse);
  });

  test('the server format is read as UTC', () {
    expect(parseLastSeen('2026-12-16 10:00:00')!.isUtc, isFalse);
    expect(parseLastSeen('2026-12-16 10:00:00')!.toUtc(),
        DateTime.utc(2026, 12, 16, 10));
  });
}
