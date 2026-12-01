import 'support/exception_drain.dart';
import 'dart:io';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:network_image_mock/network_image_mock.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:alsrori_app/utilities/timeago_locale/timeago_locale.dart';
import 'package:alsrori_app/providers/user_provider.dart';
import 'package:alsrori_app/providers/system_provider.dart';
import 'package:alsrori_app/screens/feed/feed_screen.dart';
import 'package:alsrori_app/screens/settings/settings_screen.dart';
import 'package:alsrori_app/widgets/root_dock_overlay.dart';
import 'package:alsrori_app/widgets/brand_logo.dart';

class _U extends UserNotifier {
  @override
  Map<String, dynamic> build() => {
        'user_id': '1', 'user_name': 'sample.user', 'user_fullname': 'Sample User', 'user_picture': 'https://example.com/a.jpg',
        'user_picture_default': '1', 'user_live_messages_counter': '3',
      };
}

Future<void> _loadFonts() async {
  final root = '${Platform.environment['HOME']}/alsrori/flutter335/bin/cache/artifacts/material_fonts';
  Future<ByteData> bd(String f) async => ByteData.sublistView(await File('$root/$f').readAsBytes());
  await (FontLoader('Roboto')..addFont(bd('Roboto-Regular.ttf'))..addFont(bd('Roboto-Medium.ttf'))..addFont(bd('Roboto-Bold.ttf'))).load();
  await (FontLoader('MaterialIcons')..addFont(bd('MaterialIcons-Regular.otf'))).load();
  final tj = '${Platform.environment['HOME']}/alsrori/app/assets/fonts';
  if (Directory(tj).existsSync()) {
    final f = FontLoader('Tajawal');
    for (final e in Directory(tj).listSync(recursive: true).whereType<File>().where((e) => e.path.contains('Tajawal') && e.path.endsWith('.ttf'))) {
      f.addFont(Future.value(ByteData.sublistView(e.readAsBytesSync())));
    }
    await f.load();
  }
}

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    TestWidgetsFlutterBinding.ensureInitialized();
    await EasyLocalization.ensureInitialized();
    setLocaleMessagesForLocale('ar');
    await _loadFonts();
  });
  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => Directory.systemTemp.createTempSync().path,
    );
  });

  testWidgets('Arabic header + account menu, light and dark, 360 and 320 px', (tester) async {
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final darkMode = ValueNotifier(false);
    ThemeData themeFor(bool dark) => ThemeData(
          fontFamily: 'Tajawal',
          useMaterial3: true,
          brightness: dark ? Brightness.dark : Brightness.light,
          scaffoldBackgroundColor: dark ? const Color(0xFF18191A) : const Color(0xFFF0F2F5),
        );
    await mockNetworkImagesFor(() async {
      await tester.pumpWidget(EasyLocalization(
        supportedLocales: const [Locale('ar', 'SA')],
        path: 'assets/translations',
        fallbackLocale: const Locale('ar', 'SA'),
        startLocale: const Locale('ar', 'SA'),
        child: Builder(builder: (context) => ProviderScope(
          overrides: [userProvider.overrideWith(() => _U()), systemProvider.overrideWith((ref) => {'system_uploads': 'u'})],
          child: ValueListenableBuilder<bool>(
            valueListenable: darkMode,
            builder: (context, dark, _) => MaterialApp(
              locale: context.locale,
              supportedLocales: context.supportedLocales,
              localizationsDelegates: context.localizationDelegates,
              debugShowCheckedModeBanner: false,
              theme: themeFor(dark),
              home: Column(children: [
                SizedBox(height: 70, child: Scaffold(appBar: buildFeedAppBar(context, {'user_live_messages_counter': '3'}))),
                const Expanded(child: SettingsScreen()),
              ]),
            ),
          ),
        )),
      ));
      // translations load over real async file I/O; give it real time before pumping
      await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 300)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      for (final k in ['header_menu', 'header_add', 'header_search', 'header_messages', 'account_card', 'shortcut_profile', 'shortcut_friends', 'shortcut_videos', 'shortcut_reels', 'shortcut_explore', 'shortcut_discover', 'shortcut_wallet']) {
        expect(find.byKey(Key(k)), findsOneWidget, reason: k);
      }
      expect(find.text('3'), findsOneWidget); // real unread count badge
      await tester.scrollUntilVisible(find.byKey(const Key('group_settings')), 200, scrollable: find.byType(Scrollable).first);
      await tester.tap(find.byKey(const Key('group_settings')));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.runAsync(() async {
        await precacheImage(const AssetImage(BrandLogo.assetPath), tester.element(find.byType(Scaffold).first));
      });
      await tester.pump();
      for (final dark in [false, true]) {
        for (final w in [360, 320]) {
          darkMode.value = dark;
          tester.view.physicalSize = Size(w * 3.0, 2000);
          await tester.pump();
          await tester.pump(const Duration(seconds: 1));
        drainExceptions(tester);
          await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/shell_${dark ? 'dark' : 'light'}_ar_$w.png'));
        }
      }
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 10));
      drainExceptions(tester);
    });
  });
}
