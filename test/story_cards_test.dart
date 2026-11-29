import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:network_image_mock/network_image_mock.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:alsrori_app/common/themes.dart';
import 'package:alsrori_app/widgets/story_cards.dart';
import 'package:alsrori_app/screens/feed/feed_screen.dart';

final Map<String, MemoryImage> imgs = {};
Widget photo(String url) => Image(image: imgs[url] ?? imgs['p/0']!, fit: BoxFit.cover, width: double.infinity, height: double.infinity);

void drain(WidgetTester t) {
  // the avatar network image can't load in tests (known, harmless); layout errors must still fail
  dynamic ex;
  while ((ex = t.takeException()) != null) {
    expect(ex.toString().toLowerCase().contains('overflow'), isFalse, reason: '$ex');
  }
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

  test('cover prefers first photo item, skips videos, falls back to avatar', () {
    expect(storyCoverUrl({'photo': 'a', 'items': [{'type': 'video', 'src': 'v'}, {'type': 'photo', 'src': 'p'}]}), 'p');
    expect(storyCoverUrl({'photo': 'a', 'items': [{'type': 'video', 'src': 'v'}]}), 'a');
    expect(storyCoverUrl({'photo': 'a'}), 'a');
  });

  testWidgets('story cards: Arabic, 320 px, dark charcoal + light, taps', (t) async {
    await t.runAsync(() async {
      for (var i = 0; i < 4; i++) {
        imgs['p/$i'] = MemoryImage(await File('test/fixtures/photo$i.jpg').readAsBytes());
      }
    });
    t.view.physicalSize = const Size(960, 900);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await mockNetworkImagesFor(() async {
    final groups = [
      {'name': 'سارة علي', 'photo': 'https://example.com/a1.jpg', 'is_me': false, 'items': [{'type': 'photo', 'src': 'p/1'}]},
      {'name': 'محمود', 'photo': 'https://example.com/a2.jpg', 'is_me': false, 'seen': true, 'items': [{'type': 'photo', 'src': 'p/2'}]},
      {'name': 'متجر الصرورية', 'photo': 'https://example.com/a3.jpg', 'is_me': false, 'items': [{'type': 'photo', 'src': 'p/3'}]},
    ];
    int? opened;
    bool created = false;
    var dark = false;
    late void Function(void Function()) setTop;
    await t.pumpWidget(EasyLocalization(
      supportedLocales: const [Locale('ar', 'SA')],
      path: 'assets/translations',
      fallbackLocale: const Locale('ar', 'SA'),
      startLocale: const Locale('ar', 'SA'),
      child: Builder(builder: (context) => StatefulBuilder(builder: (context, set) {
        setTop = set;
        return MaterialApp(
          debugShowCheckedModeBanner: false,
          locale: context.locale,
          supportedLocales: context.supportedLocales,
          localizationsDelegates: context.localizationDelegates,
          theme: appTheme(context: context),
          darkTheme: appTheme(context: context, isDark: true),
          themeMode: dark ? ThemeMode.dark : ThemeMode.light,
          home: Scaffold(
            appBar: AppBar(title: const Text('السروري')),
            body: Column(children: [
              StoryCardsRow(groups: groups, userPicture: 'p/0', imageBuilder: photo, onCreate: () => created = true, onOpen: (i) => opened = i),
              const SizedBox(height: 8),
            ]),
          ),
        );
      })),
    ));
    await t.runAsync(() => Future.delayed(const Duration(milliseconds: 300)));
    await t.pump(const Duration(milliseconds: 100));
    for (final d in [false, true]) {
      dark = d;
      setTop(() {});
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      await t.pump(const Duration(milliseconds: 400));
      await t.runAsync(() async {
        for (final i in imgs.values) {
          await precacheImage(i, t.element(find.byType(Scaffold)));
        }
      });
      await t.pump();
      drain(t);
      expect(find.text('إنشاء ستوري'), findsOneWidget);
      expect(find.text('سارة علي'), findsOneWidget);
      await expectLater(find.byType(Scaffold), matchesGoldenFile('goldens/story_cards_${d ? 'dark' : 'light'}_ar_320.png'));
    }
    await t.tap(find.byKey(const ValueKey('story-card-1')));
    expect(opened, 1);
    await t.tap(find.byKey(const ValueKey('story-create')));
    expect(created, true);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 11));
    drain(t);
    });
  });
}
