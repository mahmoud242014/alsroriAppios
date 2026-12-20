import 'package:flutter/widgets.dart';
import 'package:timeago_flutter/timeago_flutter.dart' as timeago;

import 'timeago_locale/timeago_locale.dart';

/// The one relative-time formatter for the app.
///
/// Arabic counts do not follow one plural rule, and timeago's Arabic gives «منذ 19 ساعات»: the count
/// takes the singular for 1, the dual for 2, the plural for 3 to 10, and the singular accusative from
/// 11 up. So 19 is «منذ 19 ساعة» and 3 is «منذ 3 ساعات». Every screen that prints a relative time
/// calls this, so no screen can drift from another.
String relativeTime(BuildContext context, DateTime time, {DateTime? now}) {
  final code = Localizations.localeOf(context).languageCode;
  if (code != 'ar') {
    setLocaleMessagesForLocale(code);
    return timeago.format(time, locale: code);
  }
  final secs = (now ?? DateTime.now()).difference(time).inSeconds.abs();
  if (secs < 60) return 'الآن';

  String count(int n, String one, String two, String few, String many) {
    if (n == 1) return one;
    if (n == 2) return two;
    if (n >= 3 && n <= 10) return few;
    return '$n $many';
  }

  final mins = secs ~/ 60;
  if (mins < 60) return 'منذ ${count(mins, 'دقيقة', 'دقيقتين', '$mins دقائق', 'دقيقة')}';
  final hours = mins ~/ 60;
  if (hours < 24) return 'منذ ${count(hours, 'ساعة', 'ساعتين', '$hours ساعات', 'ساعة')}';
  final days = hours ~/ 24;
  if (days < 7) return 'منذ ${count(days, 'يوم', 'يومين', '$days أيام', 'يومًا')}';
  final weeks = days ~/ 7;
  if (weeks < 5) return 'منذ ${count(weeks, 'أسبوع', 'أسبوعين', '$weeks أسابيع', 'أسبوعًا')}';
  final months = days ~/ 30;
  if (months < 12) return 'منذ ${count(months, 'شهر', 'شهرين', '$months أشهر', 'شهرًا')}';
  final years = days ~/ 365;
  return 'منذ ${count(years, 'سنة', 'سنتين', '$years سنوات', 'سنة')}';
}
