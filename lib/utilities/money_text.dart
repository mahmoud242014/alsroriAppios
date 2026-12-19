/// Money as the site prints it: the amount first, then one non-breaking space, then the symbol -
/// «50.00 ج.م».
///
/// The symbol is never typed into a screen. It is read from a string the site already formatted
/// (a balance, a gift price), so the next time the site's currency row changes the app follows it
/// without a code change. [kEgyptianPound] is only the starting value, before any site string has
/// been seen in this session.
const String kEgyptianPound = 'ج.م';

/// A run of digits with an optional decimal part, in either numeral set.
final RegExp _amountRun = RegExp(r'[0-9٠-٩]+(?:[.,٫][0-9٠-٩]+)?');
final RegExp _gaps = RegExp(r'[\s\u00A0\u200E\u200F]+');

/// The currency as the site last printed it.
class MoneyFormat {
  MoneyFormat._();

  static String _symbol = kEgyptianPound;
  static String get symbol => _symbol;

  /// Remembers the symbol out of a formatted string the site sent, and answers it.
  static String learn(String formatted) {
    final s = symbolOf(formatted);
    if (s.isNotEmpty) _symbol = s;
    return _symbol;
  }
}

/// The symbol alone out of "50.00 ج.م", "ج.م0.00" or "ج.م 0.00". Empty when there is none.
///
/// Only the numbers are removed, never the dots: the site's symbol is «ج.م» and stripping
/// punctuation as well used to leave «جم».
String symbolOf(String formatted) =>
    formatted.replaceAll(_amountRun, ' ').replaceAll(_gaps, ' ').trim();

/// A computed amount with the site's symbol: "50.00\u00A0ج.م".
String moneyText(String sample, num value) {
  final own = symbolOf(sample);
  final sym = own.isNotEmpty ? MoneyFormat.learn(sample) : MoneyFormat.symbol;
  return '${value.toStringAsFixed(2)}\u00A0$sym';
}

/// An amount the site already printed as a number, with the currency after it.
///
/// [currency] is the code the site sent (EGP, USD ...): the app's own symbol is used for the local
/// currency, and the code itself for anything else, so no foreign price is dressed as Egyptian.
String moneyAmount(String amount, {String currency = ''}) {
  final a = amount.trim();
  if (a.isEmpty) return a;
  final code = currency.trim().toUpperCase();
  final sym = code.isEmpty || code == 'EGP' ? MoneyFormat.symbol : code;
  return '$a\u00A0$sym';
}
