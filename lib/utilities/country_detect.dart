/// Which country the app should preselect, worked out on the phone itself.
///
/// The site works it out from the browser's time zone through its own table, and only
/// when that misses does it look at the browser's language; Egypt is what both fall back
/// to. The app answers in that same order with that same table, so the same person gets
/// the same default on the site and in the app instead of two different ones.
library;

import 'dart:io' show Platform;

import 'package:flutter/widgets.dart';
import 'package:flutter_timezone/flutter_timezone.dart';

import 'countries.dart';

/// The site's own zone table, copied from its signup page (`TZ_COUNTRY`): the IANA zone
/// the browser reports, mapped to the country the site preselects. Same zone in, same
/// country out on both surfaces, so the two cannot drift.
const Map<String, String> kSiteZoneCountries = {
  'Africa/Algiers': 'DZ',
  'Africa/Cairo': 'EG',
  'Africa/Casablanca': 'MA',
  'Africa/Djibouti': 'DJ',
  'Africa/El_Aaiun': 'MA',
  'Africa/Khartoum': 'SD',
  'Africa/Mogadishu': 'SO',
  'Africa/Nouakchott': 'MR',
  'Africa/Tripoli': 'LY',
  'Africa/Tunis': 'TN',
  'America/Anchorage': 'US',
  'America/Chicago': 'US',
  'America/Denver': 'US',
  'America/Edmonton': 'CA',
  'America/Halifax': 'CA',
  'America/Los_Angeles': 'US',
  'America/New_York': 'US',
  'America/Phoenix': 'US',
  'America/Sao_Paulo': 'BR',
  'America/Toronto': 'CA',
  'America/Vancouver': 'CA',
  'America/Winnipeg': 'CA',
  'Asia/Aden': 'YE',
  'Asia/Amman': 'JO',
  'Asia/Baghdad': 'IQ',
  'Asia/Bahrain': 'BH',
  'Asia/Beirut': 'LB',
  'Asia/Damascus': 'SY',
  'Asia/Dhaka': 'BD',
  'Asia/Dubai': 'AE',
  'Asia/Gaza': 'PS',
  'Asia/Hebron': 'PS',
  'Asia/Istanbul': 'TR',
  'Asia/Jakarta': 'ID',
  'Asia/Jayapura': 'ID',
  'Asia/Karachi': 'PK',
  'Asia/Kuala_Lumpur': 'MY',
  'Asia/Kuching': 'MY',
  'Asia/Kuwait': 'KW',
  'Asia/Makassar': 'ID',
  'Asia/Muscat': 'OM',
  'Asia/Pontianak': 'ID',
  'Asia/Qatar': 'QA',
  'Asia/Riyadh': 'SA',
  'Australia/Adelaide': 'AU',
  'Australia/Brisbane': 'AU',
  'Australia/Melbourne': 'AU',
  'Australia/Perth': 'AU',
  'Australia/Sydney': 'AU',
  'Europe/Amsterdam': 'NL',
  'Europe/Berlin': 'DE',
  'Europe/Istanbul': 'TR',
  'Europe/London': 'GB',
  'Europe/Madrid': 'ES',
  'Europe/Paris': 'FR',
  'Europe/Rome': 'IT',
  'Europe/Stockholm': 'SE',
  'Indian/Comoro': 'KM',
  'Pacific/Auckland': 'NZ',
  'Pacific/Honolulu': 'US',
};

/// The zone the phone reported at start, or null when the platform did not answer.
String? _localTimeZone;

/// The zone the detector is using, for tests and for anything that wants to show it.
String? get localTimeZone => _localTimeZone;

/// Ask the platform for its zone name once, before the app starts.
///
/// Every failure is swallowed on purpose: the phone's own region and Egypt below are the
/// site's own fallbacks, and a missing zone must never keep anyone out of signup.
Future<void> initLocalTimeZone() async {
  try {
    final info = await FlutterTimezone.getLocalTimezone();
    final name = info.identifier.trim();
    if (name.isNotEmpty) _localTimeZone = name;
  } catch (_) {
    /* the phone's region still answers */
  }
}

/// Set the zone the detector sees, without the platform channel.
@visibleForTesting
void debugSetLocalTimeZone(String? zone) => _localTimeZone = zone;

/// The country the site's table gives for a zone, or null when the table has no such zone.
AppCountry? countryForTimeZone(String? zone) {
  if (zone == null) return null;
  final code = kSiteZoneCountries[zone.trim()];
  if (code == null) return null;
  return countryByCode(code);
}

/// The region out of a locale name such as `en_EG`, `ar-EG` or `en_EG.UTF-8`.
String? regionFromLocaleName(String? name) {
  if (name == null) return null;
  final match = RegExp(r'[_-]([A-Za-z]{2})(?:[.@]|$)').firstMatch(name);
  return match?.group(1)?.toUpperCase();
}

/// The regions the phone reports, best first: the app's own locale, the rest of its
/// locale list, then the platform's locale string.
List<String> deviceRegionCandidates() {
  final codes = <String>[];
  void add(String? code) {
    final c = code?.trim().toUpperCase();
    if (c != null && c.length == 2 && !codes.contains(c)) codes.add(c);
  }

  try {
    final dispatcher = WidgetsBinding.instance.platformDispatcher;
    add(dispatcher.locale.countryCode);
    for (final locale in dispatcher.locales) {
      add(locale.countryCode);
    }
  } catch (_) {
    /* no binding yet: the platform locale below still answers */
  }
  try {
    add(regionFromLocaleName(Platform.localeName));
  } catch (_) {
    /* not on a platform that reports one */
  }
  return codes;
}

/// The country the phone's own region points at, ignoring the zone.
AppCountry? deviceRegionCountry() {
  for (final code in deviceRegionCandidates()) {
    final country = countryByCode(code);
    if (country != null) return country;
  }
  return null;
}

/// The country to preselect, in the site's own order: its zone table first, then the
/// phone's region, and null when neither answers, which leaves the caller on Egypt.
///
/// A phone set to English (United States) that sits in Cairo lands on Egypt here, the
/// same as it does on the site, because the zone answers before the language does.
AppCountry? detectPhoneCountry() {
  final byZone = countryForTimeZone(_localTimeZone);
  if (byZone != null) return byZone;
  return deviceRegionCountry();
}

/// The language to start in when the detected country's own language is one the app
/// ships: Arabic for the Arabic-speaking countries, English for the English ones, and
/// nothing at all for anywhere else, which leaves the app on its usual start.
Locale? startLocaleForCountry(AppCountry? country) {
  if (country == null) return null;
  if (country.speaksArabic) return const Locale('ar', 'SA');
  if (country.speaksEnglish) return const Locale('en', 'US');
  return null;
}

/// The language the app starts in, before anyone picks one: Arabic, the same as the site.
///
/// The phone's language and region no longer decide this. The site he runs is Arabic, the people
/// reading it are Arabic, and an app that opened in English on an Arabic phone read as broken.
/// A language the person picks in the app's own settings still wins, because this only supplies
/// the value used when no choice has been made yet.
Locale? startLocaleForDevice() => const Locale('ar', 'SA');
