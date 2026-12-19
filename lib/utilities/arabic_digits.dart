/// Numbers the way the site prints them.
///
/// The site prints Western digits — 576, not ٥٧٦ — on every count, price and number, so the app does
/// too: a count that reads differently in the app than on the site is exactly the mismatch he
/// notices. The Arabic-Indic table stays here, and this function stays the single place a screen
/// goes through, so turning it back is one change rather than a hunt through every screen.
library;

const _east = '٠١٢٣٤٥٦٧٨٩';

/// The site's digits: Latin. Kept as a function, not deleted, so every call site still goes through
/// one place and the choice is visible where it is made.
String toArabicDigits(String input) => input;

/// The Arabic-Indic form, for anything that ever needs it again.
String toEasternDigits(String input) {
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
