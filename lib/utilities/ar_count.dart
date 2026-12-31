/// Counting a noun the way the site counts it.
///
/// The site's rule, as the site's own `alr_ar_count()` answers it (measured on the deployed
/// function, not read off a draft):
///
///     0   -> 0 صديقًا مشتركًا
///     1   -> 1 صديق مشترك
///     2   -> صديقان مشتركان
///     3-10-> 3 أصدقاء مشتركون
///     11+ -> 120 صديقًا مشتركًا
///
/// This is that rule, case for case, so a number is never written one way on the site and another
/// in the app. Two things it deliberately copies even though they are not good Arabic: the dual
/// carries no digit, and 101/102/103 fall into the many form («101 صديقًا مشتركًا»). Copying the
/// site is the point; if the site ever corrects those, both change together.
///
/// [arabic] is the screen's own answer (`Localizations.localeOf(context).languageCode == 'ar'`).
/// [number] formats the numeral, so a count that already has a thousands form keeps it.
String arCount(
  int n, {
  required bool arabic,
  required String one,
  required String two,
  required String few,
  required String many,
  required String plural,
  /// The site has no zero form; a screen that wants one ("لا مشاهدات") passes it here.
  String? zero,
  String Function(int n)? number,
}) {
  final count = n < 0 ? 0 : n;
  final digits = number ?? (int value) => '$value';
  if (!arabic) return '${digits(count)} $plural';
  if (count == 0 && zero != null) return zero;
  if (count == 1) return '${digits(count)} $one';
  if (count == 2) return two;
  if (count >= 3 && count <= 10) return '${digits(count)} $few';
  return '${digits(count)} $many';
}
