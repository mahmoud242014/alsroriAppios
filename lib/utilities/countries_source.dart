/// The country list for the signup phone field.
///
/// The site answers `app/countries` with its own list, dial code included, and that is
/// preferred whenever it answers. It never blocks the form: the bundled list is what the
/// screen starts with, and a failed call simply leaves it in place.
library;

import 'countries.dart';
import 'functions.dart';

/// The site's own list, or null when it did not answer or answered with something the
/// form cannot use.
Future<List<AppCountry>?> fetchSiteCountries() async {
  try {
    final response = await sendAPIRequest('app/countries', isAuth: false);
    if (response['statusCode'] != 200) return null;
    final data = response['body']?['data'];
    if (data is! List) return null;
    final out = <AppCountry>[];
    for (final row in data) {
      if (row is! Map) continue;
      final code = '${row['country_code'] ?? ''}'.trim().toUpperCase();
      final dial = '${row['phone_code'] ?? ''}'.trim();
      if (code.length != 2 || !dial.startsWith('+')) continue;
      final english = '${row['country_name'] ?? ''}'.trim();
      final native = '${row['country_name_nativ'] ?? ''}'.trim();
      out.add(AppCountry(code, english.isEmpty ? code : english, native.isEmpty ? english : native, dial));
    }
    /* a stub or a broken answer is no better than nothing */
    if (out.length < 10) return null;
    return out;
  } catch (_) {
    return null;
  }
}
