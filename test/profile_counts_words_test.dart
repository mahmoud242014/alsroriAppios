import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/utilities/arabic_digits.dart';
import 'package:alsrori_app/widgets/profile_header.dart';

/// The counts line has to read as Arabic: Arabic-Indic digits with Arabic words from the bundle.
/// This is proven here, cheaply, rather than in a render that cannot load the bundle.
void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/shared_preferences'), (call) async => <String, Object>{});
    await EasyLocalization.ensureInitialized();
  });

  testWidgets('the three labels resolve to Arabic from the bundle', (t) async {
    late BuildContext ctx;
    await t.pumpWidget(EasyLocalization(
      supportedLocales: const [Locale('ar', 'SA')],
      path: 'assets/translations',
      fallbackLocale: const Locale('ar', 'SA'),
      startLocale: const Locale('ar', 'SA'),
      child: Builder(builder: (context) {
        ctx = context;
        return MaterialApp(
          localizationsDelegates: context.localizationDelegates,
          supportedLocales: context.supportedLocales,
          locale: context.locale,
          home: const Scaffold(body: SizedBox()),
        );
      }),
    ));
    await t.pump(const Duration(milliseconds: 200));
    expect('followers'.tr(), 'متابع');
    expect('following'.tr(), 'يتابع');
    expect('posts'.tr(), 'منشور');
  });

  test('the counts print Arabic-Indic digits with the Arabic thousands form', () {
    expect(formatCount(5700), '٥,٧ ألف');
    expect(formatCount(13), '١٣');
    expect(formatCount(0), '٠');
  });

  testWidgets('the header prints the counts with the Arabic words', (t) async {
    late BuildContext ctx;
    await t.pumpWidget(EasyLocalization(
      supportedLocales: const [Locale('ar', 'SA')],
      path: 'assets/translations',
      fallbackLocale: const Locale('ar', 'SA'),
      startLocale: const Locale('ar', 'SA'),
      child: Builder(builder: (context) {
        ctx = context;
        return MaterialApp(
          localizationsDelegates: context.localizationDelegates,
          supportedLocales: context.supportedLocales,
          locale: context.locale,
          home: const Scaffold(
            body: ProfileHeader(
              cover: '',
              avatar: '',
              name: 'محمود',
              followers: 5700,
              following: 6200,
              posts: 13,
            ),
          ),
        );
      }),
    ));
    await t.pump(const Duration(milliseconds: 200));
    final text = t.widget<Text>(find.byKey(const ValueKey('profile_header_counts')));
    final flat = text.textSpan?.toPlainText() ?? '';
    expect(flat.contains('متابع'), isTrue, reason: 'Arabic word for followers, not the key: $flat');
    expect(flat.contains('يتابع'), isTrue, reason: 'Arabic word for following: $flat');
    expect(flat.contains('منشور'), isTrue, reason: 'Arabic word for posts: $flat');
    expect(flat.contains('٥,٧'), isTrue, reason: 'Arabic-Indic digits: $flat');
  });
}
