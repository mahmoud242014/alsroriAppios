/// Numbers the way he reads them.
///
/// The profile reference prints its counts in Arabic-Indic digits with an Arabic thousands form
/// (٥,٧ ألف), and the dashboard prints its stats the same way. One formatter, used by both, so the
/// two screens can never disagree about what a number looks like.
library;

const _east = '٠١٢٣٤٥٦٧٨٩';

/// Latin digits to Arabic-Indic, one for one. Everything else is left alone.
String toArabicDigits(String input) {
  final b = StringBuffer();
  for (final r in input.runes) {
    if (r >= 48 && r <= 57) {
      b.write(_east[r - 48]);
    } else {
      b.writeCharCode(r);
    }
  }
  return b.toString();
}

/// A count as the app prints it: 0..999 as they are, then thousands with one decimal and ألف,
/// then millions with one decimal and مليون.
String formatCount(int n, {String thousands = 'ألف', String millions = 'مليون'}) {
  final neg = n < 0;
  final v = n.abs();
  String out;
  if (v < 1000) {
    out = '$v';
  } else if (v < 1000000) {
    final d = (v / 1000);
    out = '${_oneDecimal(d)} $thousands';
  } else {
    final d = (v / 1000000);
    out = '${_oneDecimal(d)} $millions';
  }
  return toArabicDigits(neg ? '-$out' : out);
}

/// One decimal, and only when it says something: 5.0 reads as 5, 5.7 as 5,7.
String _oneDecimal(double d) {
  final rounded = (d * 10).round() / 10;
  if (rounded == rounded.roundToDouble()) return '${rounded.round()}';
  return rounded.toStringAsFixed(1).replaceAll('.', ',');
}
