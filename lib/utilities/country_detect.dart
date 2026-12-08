/// Which country the app should preselect, worked out on the phone itself.
///
/// The device's own region is the cheapest signal and needs no permission and no
/// network: the phone already knows it. The SIM or network country would be a second
/// signal, but the platform layer the app already has exposes neither, so detection is
/// the device region alone. When nothing usable is found the caller keeps its default.
library;

import 'dart:io' show Platform;

import 'package:flutter/widgets.dart';

import 'countries.dart';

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

/// The country to preselect, or null when the phone's region is not one the site's
/// list carries.
AppCountry? detectPhoneCountry() {
  for (final code in deviceRegionCandidates()) {
    final country = countryByCode(code);
    if (country != null) return country;
  }
  return null;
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

/// The language the app should start in on this phone, before anyone picks one.
Locale? startLocaleForDevice() => startLocaleForCountry(detectPhoneCountry());
