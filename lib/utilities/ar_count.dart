/// Counting a noun the way the site counts it.
///
/// The site's rule, read from `includes/alsrori_arabic_plural.php` (alr_ar_count):
///
///     $n = (int)$n;
///     if ($n === 1) return $one;                        // «صديق مشترك»
///     if ($n === 2) return $two;                        // «صديقان مشتركان»
///     if ($n >= 3 && $n <= 10) return $n . ' ' . $few;  // «5 أصدقاء مشتركون»
///     return $n . ' ' . $many;                          // «14 صديقًا مشتركًا»
///
/// This is that rule, case for case, so a number is never written one way on the site and another
/// in the app. Note what it does not do: one and two carry no digit (the dual carries its own
/// number), and zero falls through to the many form. Changing either here without changing the PHP
/// puts the two back out of step.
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
  String Function(int n)? number,
}) {
  final count = n < 0 ? 0 : n;
  final digits = number ?? (int value) => '$value';
  if (!arabic) return '${digits(count)} $plural';
  if (count == 1) return one;
  if (count == 2) return two;
  if (count >= 3 && count <= 10) return '${digits(count)} $few';
  return '${digits(count)} $many';
}
