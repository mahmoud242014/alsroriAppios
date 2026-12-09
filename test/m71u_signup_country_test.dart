import 'package:easy_localization/src/localization.dart';
import 'package:easy_localization/src/translations.dart';
import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/providers/system_provider.dart';
import 'package:alsrori_app/screens/sign_up/components/sign_up_form.dart';
import 'package:alsrori_app/utilities/countries.dart';
import 'package:alsrori_app/utilities/country_detect.dart';
import 'package:alsrori_app/utilities/phone_number.dart';

const _strings = {
  'Username': 'Username',
  'Enter valid username': 'Enter valid username',
  'Email': 'Email',
  'Enter valid email': 'Enter valid email',
  'Phone number': 'Phone number',
  'Enter valid phone': 'Enter valid phone',
  'Password': 'Password',
  'Enter valid password': 'Enter valid password',
  'Sign Up': 'Sign Up',
  'Country': 'Country',
};

Future<void> pumpSignUp(WidgetTester t) async {
  t.view.physicalSize = const Size(420, 2400);
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.reset);
  await Localization.load(
    const Locale('en', 'US'),
    translations: Translations({'en_US': _strings}),
  );
  await t.pumpWidget(ProviderScope(
    overrides: [systemProvider.overrideWithValue(const {})],
    child: const MaterialApp(home: Scaffold(body: SingleChildScrollView(child: SignUpForm()))),
  ));
  for (var i = 0; i < 20; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await t.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('the region comes out of a locale name', () {
    expect(regionFromLocaleName('en_EG'), 'EG');
    expect(regionFromLocaleName('ar-eg'), 'EG');
    expect(regionFromLocaleName('en_US.UTF-8'), 'US');
    expect(regionFromLocaleName('ar'), isNull);
    expect(regionFromLocaleName(null), isNull);
  });

  test('the site list is mirrored with its own dial codes', () {
    expect(kPhoneCountries.length, 47);
    expect(countryByCode('eg')?.dial, '+20');
    expect(countryByCode('SA')?.dial, '+966');
    expect(countryByCode('US')?.dial, '+1');
    expect(countryByCode('DE')?.dial, '+49');
    expect(countryByCode('ZZ'), isNull);
    expect(countryByCode(''), isNull);
    expect(kDefaultCountry.dial, '+20', reason: 'the site starts everyone on Egypt');
  });

  test('a detected country speaks for the app language', () {
    expect(startLocaleForCountry(countryByCode('EG')), const Locale('ar', 'SA'));
    expect(startLocaleForCountry(countryByCode('SA')), const Locale('ar', 'SA'));
    expect(startLocaleForCountry(countryByCode('GB')), const Locale('en', 'US'));
    expect(startLocaleForCountry(countryByCode('TR')), isNull,
        reason: 'Turkish is not one of the two the app speaks, so nothing changes');
    expect(startLocaleForCountry(null), isNull);
  });

  test('the signup posts the number the site builds', () {
    expect(signupPhoneFields(kDefaultCountry, '01012345678'), {
      'country_code': '+20',
      'phone_number': '1012345678',
      'phone': '+201012345678',
    });
    final sa = countryByCode('SA')!;
    expect(signupPhoneFields(sa, '0512345678'), {
      'country_code': '+966',
      'phone_number': '512345678',
      'phone': '+966512345678',
    });
    expect(signupPhoneFields(sa, '+966512345678')['phone'], '+966512345678',
        reason: 'a number typed with its own code is not given it twice');
    expect(signupPhoneFields(kDefaultCountry, '')['phone'], '');
  });

  testWidgets("the phone's country is ready before anything is touched", (t) async {
    t.platformDispatcher.localeTestValue = const Locale('ar', 'EG');
    addTearDown(t.platformDispatcher.clearLocaleTestValue);
    expect(detectPhoneCountry()?.code, 'EG');

    await pumpSignUp(t);
    expect(find.byKey(const Key('signup_country')), findsOneWidget);
    expect(find.text('+20'), findsOneWidget);
    expect(find.byKey(const Key('country_flag_EG')), findsOneWidget,
        reason: "Egypt's own flag, drawn from the bundled vector");
    expect(find.byType(SvgPicture), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('another country can be picked and the number follows it', (t) async {
    t.platformDispatcher.localeTestValue = const Locale('en', 'EG');
    addTearDown(t.platformDispatcher.clearLocaleTestValue);
    await pumpSignUp(t);

    await t.tap(find.byKey(const Key('signup_country')));
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 60));
    }
    expect(find.byKey(const Key('country_picker_list')), findsOneWidget);
    expect(find.text('Saudi Arabia'), findsOneWidget);

    await t.tap(find.byKey(const Key('country_row_SA')));
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 60));
    }
    expect(find.text('+966'), findsOneWidget);
    expect(find.text('+20'), findsNothing);

    await t.enterText(find.byKey(const Key('signup_phone')), '0512345678');
    expect(signupPhoneFields(countryByCode('SA')!, '0512345678')['phone'], '+966512345678');
    await t.pumpWidget(const SizedBox());
  });

  test('the zone table is the site table, zone for zone', () {
    expect(kSiteZoneCountries.length, 60);
    expect(kSiteZoneCountries['Africa/Cairo'], 'EG');
    expect(kSiteZoneCountries['Asia/Riyadh'], 'SA');
    expect(kSiteZoneCountries['Europe/Istanbul'], 'TR');
    expect(kSiteZoneCountries['America/New_York'], 'US');
    expect(kSiteZoneCountries['Pacific/Auckland'], 'NZ');
    for (final code in kSiteZoneCountries.values.toSet()) {
      expect(countryByCode(code), isNotNull,
          reason: '$code comes out of the site\'s zone table, so the app must offer it');
    }
  });

  test('the zone answers before the language, so Cairo on an English phone is Egypt', () {
    addTearDown(() => debugSetLocalTimeZone(null));
    debugSetLocalTimeZone('Africa/Cairo');
    expect(detectPhoneCountry()?.code, 'EG');
    expect(detectPhoneCountry()?.dial, '+20');
    expect(startLocaleForDevice(), const Locale('en', 'US'),
        reason: 'the app language follows the phone, the country follows the zone');
  });

  test('a zone the site never mapped leaves the phone region answering, then Egypt', () {
    addTearDown(() => debugSetLocalTimeZone(null));
    debugSetLocalTimeZone('Pacific/Tahiti');
    expect(countryForTimeZone('Pacific/Tahiti'), isNull);
    expect(detectPhoneCountry()?.code, 'US', reason: 'the test phone is en_US');
    expect(countryForTimeZone(null), isNull);
    expect(countryForTimeZone('  '), isNull);
  });

  testWidgets('every flag in the picker is an image, never the phone font', (t) async {
    t.platformDispatcher.localeTestValue = const Locale('en', 'US');
    addTearDown(t.platformDispatcher.clearLocaleTestValue);
    addTearDown(() => debugSetLocalTimeZone(null));
    debugSetLocalTimeZone('Africa/Cairo');
    await pumpSignUp(t);

    expect(find.text('+20'), findsOneWidget, reason: 'the zone already answered for Egypt');
    expect(find.byKey(const Key('country_flag_EG')), findsOneWidget);

    await t.tap(find.byKey(const Key('signup_country')));
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 60));
    }
    expect(find.byKey(const Key('country_picker_list')), findsOneWidget);

    final sa = t.widget<CachedNetworkImage>(find.descendant(
      of: find.byKey(const Key('country_flag_SA')),
      matching: find.byType(CachedNetworkImage),
    ));
    expect(sa.imageUrl, 'https://flagcdn.com/w40/sa.png',
        reason: 'the same image the site\'s own picker draws');
    final saEmoji = String.fromCharCodes([0x1F1F8, 0x1F1E6]);
    expect(find.text(saEmoji), findsNothing, reason: 'no emoji flag anywhere in the list');
    expect(find.byType(CachedNetworkImage), findsWidgets);
    await t.pumpWidget(const SizedBox());
  });
}
