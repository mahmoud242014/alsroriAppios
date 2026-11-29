import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:alsrori_app/screens/main/main_screen.dart';
import 'package:alsrori_app/widgets/tab_navigator.dart';

class _P extends RouteInformationParser<int> {
  @override
  Future<int> parseRouteInformation(RouteInformation r) async => 0;
}

class _D extends RouterDelegate<int> with ChangeNotifier {
  final Widget w;
  _D(this.w);
  @override
  Widget build(BuildContext context) => w;
  @override
  Future<void> setNewRoutePath(int c) async {}
  @override
  Future<bool> popRoute() async => false;
}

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
  });

  {
    testWidgets('dock stays over pushed screens, back pops, keyboard hides it (light then dark, ar, 320px)', (t) async {
      bool dark = false;
      late void Function(void Function()) setTop;
      t.view.physicalSize = const Size(320 * 3, 640 * 3);
      t.view.devicePixelRatio = 3;
      addTearDown(t.view.reset);
      int tab = 0;
      final key = GlobalKey();
      await t.pumpWidget(EasyLocalization(
        supportedLocales: const [Locale('ar', 'SA')],
        path: 'assets/translations',
        fallbackLocale: const Locale('ar', 'SA'),
        startLocale: const Locale('ar', 'SA'),
        child: Builder(builder: (context) => StatefulBuilder(builder: (context, set) {
          setTop = set;
          return MaterialApp.router(
            routeInformationParser: _P(),
            routerDelegate: _D(Scaffold(
              key: key,
              extendBody: true,
              body: TabNavigator(
                navigatorKey: homeNavigatorKey,
                root: (c) => Scaffold(
                  appBar: AppBar(title: const Text('الرئيسية')),
                  body: Center(
                    child: ElevatedButton(
                      key: const ValueKey('open'),
                      onPressed: () => Navigator.of(c).push(MaterialPageRoute(
                          builder: (_) => Scaffold(appBar: AppBar(title: const Text('تفاصيل')), body: const Center(child: Text('صفحة تفصيلية'))))),
                      child: const Text('افتح'),
                    ),
                  ),
                ),
              ),
              bottomNavigationBar: FloatingDock(
                  activeIndex: tab,
                  avatarUrl: null,
                  onSelect: (i) {
                    dockSelect(i);
                    set(() => tab = i.index);
                  },
                  messagesCounter: '3',
                  notificationsCounter: '0'),
            )),
            localizationsDelegates: context.localizationDelegates,
            supportedLocales: context.supportedLocales,
            locale: context.locale,
            themeMode: dark ? ThemeMode.dark : ThemeMode.light,
            theme: ThemeData(fontFamily: 'Tajawal'),
            darkTheme: ThemeData(brightness: Brightness.dark, fontFamily: 'Tajawal'),
          );
        })),
      ));
      for (final d in [false, true]) {
        dark = d;
        setTop(() {});
        await t.runAsync(() => Future.delayed(const Duration(milliseconds: 300)));
        await t.pump(const Duration(milliseconds: 300));
        //debugPrint('DBG title=${find.text('الرئيسية').evaluate().length} dock=${find.byType(FloatingDock).evaluate().length} ins=${MediaQueryData.fromView(t.view).viewInsets}');
        expect(find.byKey(const ValueKey('dock-home')), findsOneWidget);
        // push a detail screen from the home tab: dock must remain
        await t.tap(find.byKey(const ValueKey('open')));
        await t.pump();
        await t.pump(const Duration(milliseconds: 500));
        await t.pump(const Duration(milliseconds: 500));
        await t.pump(const Duration(milliseconds: 400));
        expect(find.text('صفحة تفصيلية'), findsOneWidget);
        expect(find.byKey(const ValueKey('dock-home')), findsOneWidget);
        expect(find.byKey(const ValueKey('dock-notifications')), findsOneWidget);
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/dock_detail_${dark ? 'dark' : 'light'}_ar_320.png'));
        // system back pops the detail inside the tab
        final handled = await t.binding.handlePopRoute();
        await t.pump();
        await t.pump(const Duration(milliseconds: 500));
        await t.pump(const Duration(milliseconds: 500));
        expect(handled, isTrue);
        expect(find.text('صفحة تفصيلية'), findsNothing);
        expect(find.byKey(const ValueKey('open')), findsOneWidget);
        // dock home tap pops sections to the feed
        homeNavigatorKey.currentState!.push(MaterialPageRoute(settings: const RouteSettings(name: 'reels'), builder: (_) => const Scaffold(body: Text('ريلز'))));
        await t.pump();
        await t.pump(const Duration(milliseconds: 500));
        await t.pump(const Duration(milliseconds: 500));
        expect(homeSection.value, 'reels');
        await t.tap(find.byKey(const ValueKey('dock-home')));
        await t.pump();
        await t.pump(const Duration(milliseconds: 500));
        await t.pump(const Duration(milliseconds: 500));
        expect(find.text('ريلز'), findsNothing);
        expect(homeSection.value, isNull);
        expect(handled, isA<bool>());
        // keyboard open hides the dock
        t.view.viewInsets = const FakeViewPadding(bottom: 800);
        await t.pump();
        expect(find.byKey(const ValueKey('dock-home')), findsNothing);
        t.view.resetViewInsets();
        await t.pump();
        expect(find.byKey(const ValueKey('dock-home')), findsOneWidget);

      }
    });
  }
}
