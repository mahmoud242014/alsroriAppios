import 'package:flutter/widgets.dart';
import 'package:timeago_flutter/timeago_flutter.dart' as timeago;

import 'timeago_locale/timeago_locale.dart';

/// Relative timestamps use the same wording everywhere in the app.
String relativeTime(BuildContext context, DateTime time, {DateTime? now}) =>
    formatRelativeTime(time, locale: Localizations.localeOf(context).languageCode, now: now);

String formatRelativeTime(DateTime time, {required String locale, DateTime? now}) {
  if (locale != 'ar') {
    setLocaleMessagesForLocale(locale);
    return timeago.format(time, locale: locale, clock: now, allowFromNow: true);
  }
  final elapsed = (now ?? DateTime.now()).difference(time);
  final secs = elapsed.inSeconds.abs();
  if (secs < 60) return 'الآن';
  final prefix = elapsed.isNegative ? 'بعد' : 'منذ';

  String count(int n, String one, String two, String few, String many) {
    if (n == 1) return '$prefix $one';
    if (n == 2) return '$prefix $two';
    return '$prefix $n ${n <= 10 ? few : many}';
  }

  final minutes = secs ~/ 60;
  if (minutes < 60) return count(minutes, 'دقيقة', 'دقيقتين', 'دقائق', 'دقيقة');
  final hours = minutes ~/ 60;
  if (hours < 24) return count(hours, 'ساعة', 'ساعتين', 'ساعات', 'ساعة');
  final days = hours ~/ 24;
  if (days < 30) return count(days, 'يوم', 'يومين', 'أيام', 'يومًا');
  if (days < 365) return count(days ~/ 30, 'شهر', 'شهرين', 'أشهر', 'شهرًا');
  return count(days ~/ 365, 'سنة', 'سنتين', 'سنوات', 'سنة');
}
