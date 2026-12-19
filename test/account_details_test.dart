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

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({'x-lang': 'ar'});
    TestWidgetsFlutterBinding.ensureInitialized();
    await EasyLocalization.ensureInitialized();
  });

  setUp(() {
    saved = [];
    answer = () => ok({'status': 'success'});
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
    expect(find.byKey(const Key('account_badge_state')), findsOneWidget);
  });

  testWidgets('saving asks for the current password first, as the site does', (t) async {
    await pump(t);
    await t.tap(find.byKey(const Key('account_save')));
    await t.pump();
    expect(saved, isEmpty);
    expect(find.text('أدخل كلمة المرور الحالية للحفظ.'), findsOneWidget);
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
