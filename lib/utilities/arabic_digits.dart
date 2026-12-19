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

/// A count exactly as the site's own `abbreviate_count()` prints it.
///
/// Under 1,000 the number as it is; under a million `round(count / 1000)` and «آلاف»; otherwise
/// `round(count / 1000000)` and «ملايين». It rounds, it never carries a decimal, and there is no
/// singular form: 5,700 is «6 آلاف», not «5,7 ألف», and 1,500,000 is «2 ملايين». Copied from the
/// site's function rather than approximated, because a count that reads differently in the app is
/// the mismatch he notices.
String formatCount(int n, {String thousands = 'آلاف', String millions = 'ملايين'}) {
  final neg = n < 0;
  final v = n.abs();
  String out;
  if (v < 1000) {
    out = '$v';
  } else if (v < 1000000) {
    out = '${(v / 1000).round()} $thousands';
  } else {
    out = '${(v / 1000000).round()} $millions';
  }
  return toArabicDigits(neg ? '-$out' : out);
}
