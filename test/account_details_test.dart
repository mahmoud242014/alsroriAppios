import 'dart:convert';
import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/screens/settings/account_details_screen.dart';

/// The site's account settings: its fields, its rules, and its own sentence when it refuses.
class _Disk extends AssetLoader {
  const _Disk();
  @override
  Future<Map<String, dynamic>?> load(String path, Locale locale) async =>
      Map<String, dynamic>.from(jsonDecode(
          await File('$path/${locale.languageCode}-${locale.countryCode}.json')
              .readAsString()) as Map);
}

Map<String, dynamic> ok(Map<String, dynamic> data) => {
      'statusCode': 200,
      'body': {'status': 'success', 'data': data}
    };

void main() {
  late List<Map<String, dynamic>> saved;
  late Map<String, dynamic> Function() answer;
  late List<Map<String, dynamic>> passwords;
  late Map<String, dynamic> Function() passwordAnswer;

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({'x-lang': 'ar'});
    TestWidgetsFlutterBinding.ensureInitialized();
    await EasyLocalization.ensureInitialized();
  });

  setUp(() {
    saved = [];
    passwords = [];
    answer = () => ok({'status': 'success'});
    passwordAnswer = () => ok({'status': 'success', 'message': 'تم تحديث كلمة مرورك'});
    passwordChangeRequest = (body) async {
      passwords.add(Map<String, dynamic>.from(body));
      return passwordAnswer();
    };
    accountDetailsRequest = () async => ok({
          'firstname': 'Play',
          'lastname': 'Review',
          'username': 'playreview',
          'name_editable': true,
          'username_editable': true,
          'name_min_length': 3,
          'name_max_length': 50,
          'verified_badge_resets_on_change': true,
        });
    accountSaveRequest = (body) async {
      saved.add(Map<String, dynamic>.from(body));
      return answer();
    };
  });

  Future<void> pump(WidgetTester t) async {
    t.view.physicalSize = const Size(412 * 3, 892 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(EasyLocalization(
      supportedLocales: const [Locale('ar', 'SA')],
      path: 'assets/translations',
      assetLoader: const _Disk(),
      fallbackLocale: const Locale('ar', 'SA'),
      startLocale: const Locale('ar', 'SA'),
      child: Builder(builder: (context) => MaterialApp(
            locale: context.locale,
            localizationsDelegates: context.localizationDelegates,
            supportedLocales: context.supportedLocales,
            home: AccountDetailsScreen(onVerifiedTap: () {}),
          )),
    ));
    for (var i = 0; i < 30 && find.byKey(const Key('account_first')).evaluate().isEmpty; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 20)));
      await t.pump(const Duration(milliseconds: 40));
    }
  }

  testWidgets('the site\'s own fields and words are drawn', (t) async {
    await pump(t);
    expect(find.text('إعدادات الحساب'), findsWidgets);
    expect(find.byKey(const Key('account_first')), findsOneWidget);
    expect(find.byKey(const Key('account_username')), findsOneWidget);
    expect(find.text('تحتاج إلى إدخال كلمة مرورك الحالية لفحص الأمان'), findsOneWidget);
    expect(find.text('عنوانك على alsrori.com: أحرف وأرقام ونقاط فقط.'), findsOneWidget);
    expect(find.text('حفظ التغييرات'), findsOneWidget);
    expect(find.text('تغيير الاسم يعيد شارة التوثيق إلى غير موثّق.'), findsOneWidget);
    await t.scrollUntilVisible(find.byKey(const Key('account_badge_state')), 250,
        scrollable: find.byType(Scrollable).first);
    expect(find.byKey(const Key('account_badge_state')), findsOneWidget);
  });

  testWidgets('saving asks for the current password first, as the site does', (t) async {
    await pump(t);
    await t.tap(find.byKey(const Key('account_save')));
    await t.pump();
    expect(saved, isEmpty);
    expect(find.text('أدخل كلمة المرور الحالية للحفظ.'), findsOneWidget);
  });

  testWidgets('the country refusal sends the member to the field that holds it', (t) async {
    /* the site now refuses a name or phone change before writing when the country it holds is
       missing or unusable: that is a field on the profile to fill, not a save to retry */
    answer = () => {
          'statusCode': 400,
          'body': {'status': 'error', 'message': 'حدد بلد صالح'},
        };
    await pump(t);
    await t.enterText(find.byKey(const Key('account_password')), 'secret123');
    await t.tap(find.byKey(const Key('account_save')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));

    expect(saved.length, 1, reason: 'the save is not retried on its own');
    expect(find.text('حدد بلد صالح'), findsOneWidget, reason: 'the site speaks, not us');
    expect(find.byKey(const Key('account_country')), findsOneWidget);
    expect(find.text('تعديل الملف الشخصي'), findsOneWidget);

    /* a save that goes through clears the country notice */
    answer = () => ok({'status': 'success'});
    await t.tap(find.byKey(const Key('account_save')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(find.byKey(const Key('account_country')), findsNothing);
  });

  testWidgets('a save sends the site\'s own field names', (t) async {
    await pump(t);
    await t.enterText(find.byKey(const Key('account_password')), 'secret123');
    await t.tap(find.byKey(const Key('account_save')));
    await t.pumpAndSettle();
    expect(saved.single, {
      'firstname': 'Play',
      'lastname': 'Review',
      'username': 'playreview',
      'password': 'secret123',
    });
    expect(find.text('تم الحفظ'), findsOneWidget);
  });

  testWidgets('the site\'s refusal is shown in its own words', (t) async {
    answer = () => {
          'statusCode': 400,
          'body': {'status': 'error', 'message': 'كلمة المرور الحالية غير صحيحة'}
        };
    await pump(t);
    await t.enterText(find.byKey(const Key('account_password')), 'wrong');
    await t.tap(find.byKey(const Key('account_save')));
    await t.pumpAndSettle();
    expect(find.text('كلمة المرور الحالية غير صحيحة'), findsOneWidget);
  });

  testWidgets('the email and the phone go only when they changed', (t) async {
    await pump(t);
    await t.enterText(find.byKey(const Key('account_password')), 'secret123');
    await t.tap(find.byKey(const Key('account_save')));
    await t.pumpAndSettle();
    expect(saved.single.containsKey('email'), isFalse);
    expect(saved.single.containsKey('phone'), isFalse);
    await t.enterText(find.byKey(const Key('account_email')), 'new@alsrori.com');
    await t.enterText(find.byKey(const Key('account_password')), 'secret123');
    await t.tap(find.byKey(const Key('account_save')));
    await t.pumpAndSettle();
    expect(saved.last['email'], 'new@alsrori.com');
  });

  testWidgets('the password change refuses a mismatch here, before the site is asked', (t) async {
    await pump(t);
    await t.scrollUntilVisible(find.byKey(const Key('password_save')), 250,
        scrollable: find.byType(Scrollable).first);
    await t.enterText(find.byKey(const Key('password_current')), 'old');
    await t.enterText(find.byKey(const Key('password_new')), 'a1');
    await t.enterText(find.byKey(const Key('password_confirm')), 'a2');
    await t.tap(find.byKey(const Key('password_save')));
    await t.pump();
    expect(passwords, isEmpty);
    expect(find.text('كلمات المرور غير متطابقة'), findsOneWidget);
  });

  testWidgets('the site\'s password refusal is shown in its own words', (t) async {
    passwordAnswer = () => {
          'statusCode': 400,
          'body': {'status': 'error', 'message': 'كلمة المرور الحالية غير صحيحة'}
        };
    await pump(t);
    await t.scrollUntilVisible(find.byKey(const Key('password_save')), 250,
        scrollable: find.byType(Scrollable).first);
    await t.enterText(find.byKey(const Key('password_current')), 'wrong');
    await t.enterText(find.byKey(const Key('password_new')), 'a1');
    await t.enterText(find.byKey(const Key('password_confirm')), 'a1');
    await t.tap(find.byKey(const Key('password_save')));
    await t.pumpAndSettle();
    expect(passwords.length, 1);
    expect(passwords.single, {'current': 'wrong', 'new': 'a1', 'confirm': 'a1'});
    expect(find.text('كلمة المرور الحالية غير صحيحة'), findsOneWidget);
  });

  testWidgets('a username outside the site\'s rule is refused before it is sent', (t) async {
    await pump(t);
    await t.enterText(find.byKey(const Key('account_username')), 'play review!');
    await t.enterText(find.byKey(const Key('account_password')), 'secret123');
    await t.tap(find.byKey(const Key('account_save')));
    await t.pump();
    expect(saved, isEmpty);
    expect(find.text('عنوانك على alsrori.com: أحرف وأرقام ونقاط فقط.'), findsWidgets);
  });
}
