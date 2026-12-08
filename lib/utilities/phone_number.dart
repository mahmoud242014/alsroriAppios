/// Phone numbers the way the site's sign-in takes them.
///
/// The site reads `phone_number` as the national number next to a separate
/// `country_code`: it strips non-digits, drops a leading zero and builds the
/// E.164 identifier itself. Sending a full international number would make it
/// add the code twice, so the app sends the national digits.
library;

import 'countries.dart';

String _digits(String s) => s.replaceAll(RegExp(r'[^0-9]'), '');

/// The national digits for [raw], given the dial code the user picked.
///
/// A number typed with a leading `+` or `00` is treated as international, so a
/// dial code it already carries is removed once; a plain national number is
/// left alone apart from its leading zeros.
String nationalDigits(String raw, {String dialCode = '+20'}) {
  final s = raw.trim();
  final code = _digits(dialCode);
  final international = s.startsWith('+') || s.startsWith('00');
  var d = _digits(s);
  if (international) {
    if (d.startsWith('00')) d = d.substring(2);
    if (code.isNotEmpty && d.startsWith(code)) d = d.substring(code.length);
  }
  while (d.startsWith('0')) {
    d = d.substring(1);
  }
  return d;
}

/// The whole number as one string, for showing back to him.
String e164(String dialCode, String raw) {
  final code = _digits(dialCode);
  final n = nationalDigits(raw, dialCode: dialCode);
  return n.isEmpty ? '' : '+$code$n';
}

/// The phone fields the site's own signup form posts for [typed]: the hidden
/// `country_code`, the national number in `phone_number`, and `phone` built the way the
/// site's script builds it, the dial code in front of the digits with their leading
/// zeros dropped.
Map<String, String> signupPhoneFields(AppCountry country, String typed) {
  final national = nationalDigits(typed, dialCode: country.dial);
  return {
    'country_code': country.dial,
    'phone_number': national,
    'phone': national.isEmpty ? '' : '${country.dial}$national',
  };
}

/// Whether this reads as a phone number rather than a username or an email.
bool looksLikePhone(String raw) {
  if (raw.contains('@')) return false;
  return _digits(raw).length >= 7;
}
