import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:alsrori_app/screens/feed/ad_campaign_screens.dart';
import 'package:alsrori_app/screens/feed/wallet_money_screens.dart';

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    TestWidgetsFlutterBinding.ensureInitialized();
    await EasyLocalization.ensureInitialized();
    ByteData tj(List<int> b) => ByteData.sublistView(Uint8List.fromList(b));
    await (FontLoader('Tajawal')
          ..addFont(File('assets/fonts/Tajawal/Tajawal-Regular.ttf').readAsBytes().then(tj))
          ..addFont(File('assets/fonts/Tajawal/Tajawal-Bold.ttf').readAsBytes().then(tj)))
        .load();
    final mi = '${Platform.environment['HOME']}/alsrori/flutter335/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf';
    await (FontLoader('MaterialIcons')..addFont(File(mi).readAsBytes().then(tj))).load();
    setWalletCaps({'topup_bank': true, 'withdraw': true, 'points_withdraw': true, 'pin_reset': true});
  });

  testWidgets('money screens, Arabic 320x500 with keyboard, dark', (t) async {
    final dark = true;

    t.view.physicalSize = const Size(960, 1500); // 320 x 500 logical, short phone
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    Widget app(Widget home) => EasyLocalization(
          supportedLocales: const [Locale('ar', 'SA')],
          path: 'assets/translations',
          fallbackLocale: const Locale('ar', 'SA'),
          startLocale: const Locale('ar', 'SA'),
          child: Builder(
              builder: (context) => MaterialApp(
                    locale: context.locale,
                    supportedLocales: context.supportedLocales,
                    localizationsDelegates: context.localizationDelegates,
                    theme: ThemeData(brightness: Brightness.light, fontFamily: 'Tajawal', useMaterial3: true, colorSchemeSeed: Colors.indigo),
                    darkTheme: ThemeData(brightness: Brightness.dark, fontFamily: 'Tajawal', useMaterial3: true, colorSchemeSeed: Colors.indigo),
                    themeMode: dark ? ThemeMode.dark : ThemeMode.light,
                    debugShowCheckedModeBanner: false,
                    home: home,
                  )),
        );
    Future<void> settle() async {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 200)));
      for (var i = 0; i < 5; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
    }

    Future<String?> upload(BuildContext c, void Function(bool) b) async => 'photos/r.jpg';
    Future<Map<String, dynamic>> post(String p, Map<String, dynamic> b) async => {'statusCode': 200, 'body': {}};

    Future<void> shot(String n) => expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/${n}_ar_320x500_kb_dark.png'));
    t.view.viewInsets = const FakeViewPadding(bottom: 600); // keyboard ~200 logical px
    addTearDown(t.view.resetViewInsets);
    await t.pumpWidget(app(PinResetRequestScreen(post: post, uploader: upload)));
    await settle();
    await t.enterText(find.byKey(const Key('reset_wa')), '01000000001');
    await settle();
    await shot('small_pin_reset_keyboard');
    await t.scrollUntilVisible(find.byKey(const Key('reset_name')), -150, scrollable: find.byType(Scrollable).first);
    await t.enterText(find.byKey(const Key('reset_name')), 'Sara Ali');
    await t.enterText(find.byKey(const Key('reset_phone')), '01000000000');
    await t.scrollUntilVisible(find.byKey(const Key('reset_doc')), 150, scrollable: find.byType(Scrollable).first);
    await t.tap(find.byKey(const Key('reset_doc')));
    await settle();
    t.view.resetViewInsets();
    await settle();
    await t.scrollUntilVisible(find.byKey(const Key('reset_submit')), 150, scrollable: find.byType(Scrollable).first);
    await t.tap(find.byKey(const Key('reset_submit')));
    await settle();
    await shot('small_pin_reset_review');
    await t.tap(find.byKey(const ValueKey('money-confirm')));
    await settle();
  });
}
