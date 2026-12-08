/// The site's own country list for the phone field, mirrored exactly: the same codes,
/// the same dial codes and the same two names. The site's signup form posts a hidden
/// `country_code` next to the national number and builds `phone` as dial + digits, so
/// the app reads the same list and composes the number the same way.
///
/// Source: the `COUNTRIES_DATA` array the site's own signup page ships inline.
library;

class AppCountry {
  const AppCountry(this.code, this.nameEn, this.nameAr, this.dial);

  /// ISO 3166-1 alpha-2, upper case, the way the site writes it.
  final String code;
  final String nameEn;
  final String nameAr;

  /// The dial code with its leading `+`, as the site writes it.
  final String dial;

  /// The name to show: Arabic when the app is in Arabic, English otherwise, which is
  /// all the site itself carries.
  String name(bool arabic) => arabic ? nameAr : nameEn;

  /// Whether the country's own language is Arabic.
  bool get speaksArabic => _arabicCountries.contains(code);

  /// Whether the country's own language is English.
  bool get speaksEnglish => _englishCountries.contains(code);

  @override
  String toString() => '$code $dial';
}

const Set<String> _arabicCountries = {
  'AE',
  'BH',
  'DJ',
  'DZ',
  'EG',
  'IQ',
  'JO',
  'KM',
  'KW',
  'LB',
  'LY',
  'MA',
  'MR',
  'OM',
  'PS',
  'QA',
  'SA',
  'SD',
  'SO',
  'SY',
  'TN',
  'YE'
};

const Set<String> _englishCountries = {
  'AU',
  'CA',
  'GB',
  'NZ',
  'US'
};

/// The site's default when nothing is detected: Egypt, `+20`.
const AppCountry kDefaultCountry = AppCountry('EG', 'Egypt', 'مصر', '+20');

/// Every country the site's phone field offers, in the site's own order.
const List<AppCountry> kPhoneCountries = [
  AppCountry('EG', 'Egypt', 'مصر', '+20'),
  AppCountry('SA', 'Saudi Arabia', 'المملكة العربية السعودية', '+966'),
  AppCountry('AE', 'United Arab Emirates', 'الإمارات العربية المتحدة', '+971'),
  AppCountry('KW', 'Kuwait', 'الكويت', '+965'),
  AppCountry('QA', 'Qatar', 'قطر', '+974'),
  AppCountry('BH', 'Bahrain', 'البحرين', '+973'),
  AppCountry('OM', 'Oman', 'عُمان', '+968'),
  AppCountry('JO', 'Jordan', 'الأردن', '+962'),
  AppCountry('IQ', 'Iraq', 'العراق', '+964'),
  AppCountry('PS', 'Palestine', 'فلسطين', '+970'),
  AppCountry('LB', 'Lebanon', 'لبنان', '+961'),
  AppCountry('SY', 'Syria', 'سوريا', '+963'),
  AppCountry('YE', 'Yemen', 'اليمن', '+967'),
  AppCountry('LY', 'Libya', 'ليبيا', '+218'),
  AppCountry('SD', 'Sudan', 'السودان', '+249'),
  AppCountry('TN', 'Tunisia', 'تونس', '+216'),
  AppCountry('DZ', 'Algeria', 'الجزائر', '+213'),
  AppCountry('MA', 'Morocco', 'المغرب', '+212'),
  AppCountry('MR', 'Mauritania', 'موريتانيا', '+222'),
  AppCountry('SO', 'Somalia', 'الصومال', '+252'),
  AppCountry('DJ', 'Djibouti', 'جيبوتي', '+253'),
  AppCountry('KM', 'Comoros', 'جزر القمر', '+269'),
  AppCountry('TR', 'Turkey', 'تركيا', '+90'),
  AppCountry('US', 'United States', 'الولايات المتحدة الأمريكية', '+1'),
  AppCountry('GB', 'United Kingdom', 'المملكة المتحدة', '+44'),
  AppCountry('CA', 'Canada', 'كندا', '+1'),
  AppCountry('DE', 'Germany', 'ألمانيا', '+49'),
  AppCountry('FR', 'France', 'فرنسا', '+33'),
  AppCountry('IT', 'Italy', 'إيطاليا', '+39'),
  AppCountry('ES', 'Spain', 'إسبانيا', '+34'),
  AppCountry('NL', 'Netherlands', 'هولندا', '+31'),
  AppCountry('SE', 'Sweden', 'السويد', '+46'),
  AppCountry('NO', 'Norway', 'النرويج', '+47'),
  AppCountry('DK', 'Denmark', 'الدنمارك', '+45'),
  AppCountry('CH', 'Switzerland', 'سويسرا', '+41'),
  AppCountry('AT', 'Austria', 'النمسا', '+43'),
  AppCountry('BE', 'Belgium', 'بلجيكا', '+32'),
  AppCountry('RU', 'Russia', 'روسيا', '+7'),
  AppCountry('CN', 'China', 'الصين', '+86'),
  AppCountry('IN', 'India', 'الهند', '+91'),
  AppCountry('PK', 'Pakistan', 'باكستان', '+92'),
  AppCountry('BD', 'Bangladesh', 'بنغلاديش', '+880'),
  AppCountry('ID', 'Indonesia', 'إندونيسيا', '+62'),
  AppCountry('MY', 'Malaysia', 'ماليزيا', '+60'),
  AppCountry('AU', 'Australia', 'أستراليا', '+61'),
  AppCountry('NZ', 'New Zealand', 'نيوزيلندا', '+64'),
  AppCountry('BR', 'Brazil', 'البرازيل', '+55'),
];

/// The country for an ISO code, or null when the site's list has no such country.
AppCountry? countryByCode(String? code) {
  if (code == null) return null;
  final c = code.trim().toUpperCase();
  if (c.length != 2) return null;
  for (final country in kPhoneCountries) {
    if (country.code == c) return country;
  }
  return null;
}
