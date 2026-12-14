import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart' show TestDefaultBinaryMessengerBinding, TestWidgetsFlutterBinding;
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/widgets/profile_header.dart';

/// Renders the profile header at the two widths he uses, with the real Arabic font, so the result
/// can be looked at rather than described. Run with --update-goldens to write the PNGs.
Future<void> _loadFonts() async {
  Future<void> load(String family, List<String> paths) async {
    final loader = FontLoader(family);
    for (final p in paths) {
      final f = File(p);
      if (!f.existsSync()) continue;
      loader.addFont(Future.value(ByteData.view(f.readAsBytesSync().buffer)));
    }
    await loader.load();
  }

  await load('Tajawal', [
    'assets/fonts/Tajawal/Tajawal-Regular.ttf',
    'assets/fonts/Tajawal/Tajawal-Bold.ttf',
  ]);
  /* the Material icon font, so a glyph draws as a glyph instead of an empty box */
  final flutterRoot = Platform.environment['FLUTTER_ROOT'] ?? '';
  final icons = '$flutterRoot/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf';
  if (File(icons).existsSync()) {
    final loader = FontLoader('MaterialIcons');
    loader.addFont(Future.value(ByteData.view(File(icons).readAsBytesSync().buffer)));
    await loader.load();
  }
  await load('Poppins', [
    'assets/fonts/Poppins/Poppins-Regular.ttf',
    'assets/fonts/Poppins/Poppins-Bold.ttf',
  ]);
}

Widget _host({required bool mine, required String name, required String bio}) => EasyLocalization(
      /* the render has to show the screen he sees: Arabic words from the bundle, not fallback keys */
      supportedLocales: const [Locale('ar', 'SA')],
      path: 'assets/translations',
      fallbackLocale: const Locale('ar', 'SA'),
      startLocale: const Locale('ar', 'SA'),
      child: Builder(
        builder: (context) => MaterialApp(
          debugShowCheckedModeBanner: false,
          /* without these the widget tree has no EasyLocalization to read, and every tr() falls back
             to its key - which is why the render still said followers instead of متابع */
          localizationsDelegates: context.localizationDelegates,
          supportedLocales: context.supportedLocales,
          locale: context.locale,
          theme: ThemeData.dark(useMaterial3: true).copyWith(
            scaffoldBackgroundColor: const Color(0xFF1C1E21),
            colorScheme: const ColorScheme.dark(
              primary: Color(0xFF1877F2),
              surface: Color(0xFF1C1E21),
            ),
            textTheme: ThemeData.dark().textTheme.apply(fontFamily: 'Tajawal'),
          ),
          home: Scaffold(
            body: SingleChildScrollView(
              child: ProfileHeader(
                cover: '',
                avatar: '',
                name: name,
                handle: 'mahm0ud_3li',
                verified: true,
                bio: bio,
                followers: 5700,
                following: 6200,
                posts: 13,
                mine: mine,
                note: 'ملاحظة قصيرة',
                details: const [
                  ProfileHeaderDetail(Icons.work_outline, 'مصمم ويب ومطور'),
                  ProfileHeaderDetail(Icons.place_outlined, 'الهرم، الجيزة'),
                  ProfileHeaderDetail(Icons.alternate_email, '@mahm0ud_3li'),
                ],
                onPrimary: () {},
                onSecondary: () {},
              ),
            ),
          ),
        ),
      ),
    );

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    /* the bundle's loader reads the saved locale through shared_preferences, which has no plugin in
       a widget test: answer that channel with an empty map so the Arabic bundle still loads */
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/shared_preferences'), (call) async => <String, Object>{});
    await EasyLocalization.ensureInitialized();
    await _loadFonts();
  });

  Future<void> render(WidgetTester t, double width, double height, Widget child, String file) async {
    t.view.physicalSize = Size(width, height);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);
    await t.pumpWidget(child);
    /* the bundle loads asynchronously, so give it frames to arrive before the picture is taken */
    await t.pump(const Duration(milliseconds: 200));
    await t.pump(const Duration(milliseconds: 200));
    await expectLater(find.byType(ProfileHeader), matchesGoldenFile(file));
  }

  testWidgets('the name is in the tree, has size, and paints', (t) async {
    await render(t, 360, 760, _host(mine: true, name: 'محمود علي', bio: 'سطر'), 'goldens/profile_header_360_owner.png');
    final f = find.byKey(const ValueKey('profile_name'));
    expect(f, findsOneWidget, reason: 'the name widget has to exist');
    final size = t.getSize(f);
    final rect = t.getRect(f);
    // ignore: avoid_print
    print('NAME SIZE ${size.width}x${size.height} RECT $rect');
    expect(size.width, greaterThan(0));
    expect(size.height, greaterThan(0));
  });

  testWidgets('the owner sees the owner pair at 360', (t) async {
    await render(t, 360, 760, _host(mine: true, name: 'محمود علي', bio: 'مصمم ويب ومطور ومحاسب ومصمم إعلانات على السوشيال ميديا'), 'goldens/profile_header_360_owner.png');
  });

  testWidgets('a visitor sees the visitor pair at 412', (t) async {
    await render(t, 412, 900, _host(mine: false, name: 'محمود علي', bio: 'مصمم ويب ومطور ومحاسب ومصمم إعلانات على السوشيال ميديا'), 'goldens/profile_header_412_visitor.png');
  });
}
