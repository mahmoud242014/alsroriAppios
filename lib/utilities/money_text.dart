/// The site writes some fields as HTML for its own templates: the wallet balance arrives as
/// `<span dir="ltr">988,591.00</span> EGP`, and once it was escaped on the way it arrives as
/// `&lt;span dir="ltr"&gt;...`. Every money string passes through here before it is printed, so a
/// tag or an entity can never reach a screen as characters. Whitespace is left exactly as it came:
/// the site's non-breaking space between the amount and the symbol is part of its own formatting.
final RegExp _markupTag = RegExp(r'<\s*/?\s*[a-zA-Z][^<>]{0,300}>');
final RegExp _entityRun =
    RegExp(r'&(#[0-9]{1,7}|#[xX][0-9a-fA-F]{1,6}|[a-zA-Z][a-zA-Z0-9]{1,31});');
const Map<String, String> _namedEntities = {
  'amp': '&',
  'lt': '<',
  'gt': '>',
  'quot': '"',
  'apos': "'",
  'nbsp': '\u00A0',
  'mdash': '\u2014',
  'ndash': '\u2013',
  'hellip': '\u2026',
  'lsquo': '\u2018',
  'rsquo': '\u2019',
  'ldquo': '\u201C',
  'rdquo': '\u201D',
  'times': '\u00D7',
  'minus': '\u2212',
};

String _decodeEntityRun(String text) => text.replaceAllMapped(_entityRun, (m) {
      final body = m.group(1)!;
      if (body.startsWith('#')) {
        final hex = body.length > 1 && (body[1] == 'x' || body[1] == 'X');
        final code = int.tryParse(hex ? body.substring(2) : body.substring(1), radix: hex ? 16 : 10);
        if (code == null || code <= 0 || code > 0x10FFFF) return m.group(0)!;
        return String.fromCharCode(code);
      }
      return _namedEntities[body.toLowerCase()] ?? m.group(0)!;
    });

/// The same cleaning the rest of the app does, without a dependency on the markup package: the
/// entities are decoded (twice-escaped text is common on the site), then every tag is removed, and
/// the loop repeats because a decoded `&lt;span&gt;` is a tag too.
/// A tag whose opening bracket was already eaten by an earlier decode, the way the site's own
/// `nl2br`/escaping round trip leaves it: `span dir="ltr">988,804.00</span> EGP`. Only a tag name
/// followed by real attribute syntax matches, so an ordinary word is never cut.
final RegExp _cutTagFragment = RegExp(
    r'(?:span|div|p|b|i|em|strong|a|ul|ol|li|h[1-6])\b(?:\s+[a-zA-Z_-]+\s*=\s*"[^"]*")*\s*/?>',
    caseSensitive: false);

String plainMoneyText(String value) {
  var out = value;
  for (var i = 0; i < 3; i++) {
    final next = _decodeEntityRun(out)
        .replaceAll(_markupTag, '')
        .replaceAll(_cutTagFragment, '')
        /* a closing tag whose bracket went the same way */
        .replaceAll(RegExp(r'</\s*[a-zA-Z][^<>]{0,40}>'), '')
        /* and the leftover attributes of a tag whose name went too: `dir="ltr">150.00` */
        .replaceAll(RegExp(r'\b[a-zA-Z_-]+\s*=\s*"[^"]*"\s*>'), '');
    if (next == out) break;
    out = next;
  }
  return out.replaceAll(RegExp(r'^[>\s]+'), '').trim();
}

/// Money as the site prints it: the amount first, then one non-breaking space, then the symbol -
/// «50.00 ج.م».
///
/// The symbol is never typed into a screen. It is read from a string the site already formatted
/// (a balance, a gift price), so the next time the site's currency row changes the app follows it
/// without a code change. [kEgyptianPound] is only the starting value, before any site string has
/// been seen in this session.
const String kEgyptianPound = 'ج.م';

/// The order, which is the site's and is not to be "fixed" back:
///
/// the amount, one non-breaking space, then «ج.م», inside a right-to-left run. The site's page is
/// right-to-left, and in that context the Arabic run «ج.م» lands on the LEFT of the digits - the
/// site worker measured the glyph rectangles on the live page, on the wallet balance and the cart
/// total alike. The app prints the same string in the same direction, so a phone set to Arabic
/// shows the symbol on the left, exactly as the website does.
///
/// Do not force these strings left-to-right and do not wrap them in an LTR isolate: that flips the
/// symbol to the right and the app stops matching the site.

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
///
/// Thousands are grouped the way the site prints them («988,655.00»), because the site sends its
/// big figures grouped and a phone that dropped the separators looked like a different number.
String moneyText(String sample, num value) {
  final own = symbolOf(sample);
  final sym = own.isNotEmpty ? MoneyFormat.learn(sample) : MoneyFormat.symbol;
  return '${_grouped(value)}\u00A0$sym';
}

/// The site spells the local currency more than one way («م.ج» in one field, «ج.م» in another,
/// «ج م» when a field lost its dot). The app prints one spelling, so the same money never shows
/// two different symbols on the same screen.
String normalizeCurrency(String symbol) {
  final letters = symbol.replaceAll(RegExp(r'[^\u0600-\u06FF]'), '');
  if (letters == 'جم' || letters == 'مج') return kEgyptianPound;
  return symbol.trim();
}

/// An amount with a symbol the caller already resolved: "988,655.00\u00A0ج.م".
///
/// [moneyText] learns the symbol from a sample string; this one takes it as it is, for the fields
/// whose symbol the site sends in its own field (the ads block does).
String moneyWith(num value, String sym) => '${_grouped(value)}\u00A0$sym';

/// 988655.5 -> "988,655.50"
String _grouped(num value) {
  final fixed = value.abs().toStringAsFixed(2);
  final dot = fixed.indexOf('.');
  final whole = fixed.substring(0, dot);
  final buffer = StringBuffer();
  for (var i = 0; i < whole.length; i++) {
    if (i > 0 && (whole.length - i) % 3 == 0) buffer.write(',');
    buffer.write(whole[i]);
  }
  return '${value < 0 ? '-' : ''}$buffer${fixed.substring(dot)}';
}

/// An amount the site already printed as a number, with the currency after it.
///
/// [currency] is the code the site sent (EGP, USD ...): the app's own symbol is used for the local
/// currency, and the code itself for anything else, so no foreign price is dressed as Egyptian.
String moneyAmount(String amount, {String currency = ''}) {
  final a = plainMoneyText(amount);
  if (a.isEmpty) return a;
  final code = currency.trim().toUpperCase();
  final sym = code.isEmpty || code == 'EGP' ? MoneyFormat.symbol : code;
  return '$a\u00A0$sym';
}

/// A money string the site already formatted, in the site's own order and direction.
///
/// It is a pass-through on purpose: the string is printed as it arrived, and the surrounding
/// right-to-left layout puts the symbol on the left of the digits, as on the site.
String moneyIsolated(String formatted) {
  final s = plainMoneyText(formatted);
  if (s.isEmpty) return s;
  MoneyFormat.learn(s);
  return s;
}

/// A money string that may have arrived without its symbol.
///
/// The wallet's history rows send `-125,000.00` with no currency while the balance above them
/// carries «ج.م». A number with no currency is not money to a reader, so the symbol the site has
/// already shown is attached here, once, for every screen that prints an amount.
String moneyWithSymbol(String formatted) {
  final s = plainMoneyText(formatted);
  if (s.isEmpty) return s;
  /* a lone minus or plus is not a currency: only an Arabic-letter run counts as the symbol */
  final own = symbolOf(s).replaceAll(RegExp(r'[^\u0600-\u06FF]'), '');
  if (own.isNotEmpty) return moneyIsolated(s);
  return '$s\u00A0${MoneyFormat.symbol}';
}

/// An amount with a direction: `-125,000.00 ج.م`.
///
/// The sign is inside a left-to-right isolate, because in the surrounding right-to-left layout a
/// bare minus is thrown to the far end of the number and «-125,000.00» prints as «125,000.00-».
String moneySigned(String formatted, {required bool outgoing}) {
  final digits = plainMoneyText(formatted);
  if (digits.isEmpty) return digits;
  final sign = outgoing ? '-' : '+';
  return '\u2066$sign$digits\u2069\u00A0${MoneyFormat.symbol}';
}
