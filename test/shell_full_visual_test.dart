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

  testWidgets('full shell: account tab under the floating dock, safe area, scrolled to the bottom, light/dark', (tester) async {
    tester.view.devicePixelRatio = 3;
    tester.view.physicalSize = const Size(360 * 3.0, 780 * 3.0);
    addTearDown(tester.view.reset);
    final darkMode = ValueNotifier(false);
    final changed = ValueNotifier(0);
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
              theme: ThemeData(
                fontFamily: 'Tajawal',
                useMaterial3: true,
                brightness: dark ? Brightness.dark : Brightness.light,
                scaffoldBackgroundColor: dark ? const Color(0xFF18191A) : const Color(0xFFF0F2F5),
              ),
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(padding: const EdgeInsets.only(top: 47, bottom: 34)),
                child: RootDockOverlay(
                  listenable: changed,
                  showOn: () => true,
                  user: const {'user_live_messages_counter': '3', 'user_live_notifications_counter': '0'},
                  activeIndex: () => 4,
                  child: child!,
                ),
              ),
              home: const SettingsScreen(),
            ),
          ),
        )),
      ));
      // translations load over real async file I/O; give it real time before pumping
      await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 300)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.scrollUntilVisible(find.byKey(const Key('group_settings')), 200, scrollable: find.byType(Scrollable).first);
      await tester.tap(find.byKey(const Key('group_settings')));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.scrollUntilVisible(find.byKey(const Key('sign_out')), 300, scrollable: find.byType(Scrollable).first);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -400));
      await tester.pump(const Duration(milliseconds: 400));
      for (final dark in [false, true]) {
        darkMode.value = dark;
        tester.view.physicalSize = const Size(360 * 3.0, 780 * 3.0);
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        drainExceptions(tester);
        // the last item (sign out) must be reachable above the dock after scrolling
        final signOut = tester.getRect(find.byKey(const Key('sign_out')));
        expect(signOut.bottom <= 780 - 34 - RootDockOverlay.barHeight + 1, isTrue, reason: 'sign out is covered by the dock: ${signOut.bottom}');
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/shell_full_${dark ? 'dark' : 'light'}_ar_360.png'));
      }
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 10));
      drainExceptions(tester);
    });
  });
}
