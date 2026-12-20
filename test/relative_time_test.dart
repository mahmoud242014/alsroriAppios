import 'package:alsrori_app/utilities/relative_time.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime.utc(2026, 12, 20);
  String past(Duration elapsed) => formatRelativeTime(now.subtract(elapsed), locale: 'ar', now: now);

  test('Arabic minute, hour and day counts use singular, dual and plural correctly', () {
    expect(past(const Duration(minutes: 1)), 'منذ دقيقة');
    expect(past(const Duration(minutes: 2)), 'منذ دقيقتين');
    expect(past(const Duration(minutes: 5)), 'منذ 5 دقائق');
    expect(past(const Duration(minutes: 20)), 'منذ 20 دقيقة');
    expect(past(const Duration(hours: 1)), 'منذ ساعة');
    expect(past(const Duration(hours: 2)), 'منذ ساعتين');
    expect(past(const Duration(hours: 3)), 'منذ 3 ساعات');
    expect(past(const Duration(hours: 19)), 'منذ 19 ساعة');
    expect(past(const Duration(days: 3)), 'منذ 3 أيام');
    expect(past(const Duration(days: 11)), 'منذ 11 يومًا');
    expect(past(const Duration(days: 360)), 'منذ 12 شهرًا');
    expect(past(const Duration(days: 365)), 'منذ سنة');
  });

  test('today and future values are not described as in the past', () {
    expect(past(const Duration(seconds: 12)), 'الآن');
    expect(formatRelativeTime(now.add(const Duration(minutes: 5)), locale: 'ar', now: now), 'بعد 5 دقائق');
    expect(formatRelativeTime(now.subtract(const Duration(hours: 3)), locale: 'en', now: now), '3 hours ago');
  });
}
