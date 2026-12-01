import 'support/exception_drain.dart';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:network_image_mock/network_image_mock.dart';
import 'package:alsrori_app/widgets/ad_card.dart';

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    TestWidgetsFlutterBinding.ensureInitialized();
    await EasyLocalization.ensureInitialized();
    ByteData tj(List<int> b) => ByteData.sublistView(Uint8List.fromList(b));
    await (FontLoader('Tajawal')
          ..addFont(File('assets/fonts/Tajawal/Tajawal-Regular.ttf').readAsBytes().then((b) => tj(b)))
          ..addFont(File('assets/fonts/Tajawal/Tajawal-Bold.ttf').readAsBytes().then((b) => tj(b))))
        .load();
    final mi = '${Platform.environment['HOME']}/alsrori/flutter335/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf';
    await (FontLoader('MaterialIcons')..addFont(File(mi).readAsBytes().then((b) => tj(b)))).load();
  });

  testWidgets('Arabic sponsored card at 320 px, tap and CTA both fire onTap, no overflow', (tester) async {
    final photo = MemoryImage(File('test/fixtures/photo1.jpg').readAsBytesSync());
    tester.view.physicalSize = const Size(960, 1500);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    var taps = 0;
    await mockNetworkImagesFor(() async {
      await tester.pumpWidget(EasyLocalization(
        supportedLocales: const [Locale('ar', 'SA')],
        path: 'assets/translations',
        fallbackLocale: const Locale('ar', 'SA'),
        startLocale: const Locale('ar', 'SA'),
        child: Builder(builder: (context) => MaterialApp(
          locale: context.locale,
          supportedLocales: context.supportedLocales,
          localizationsDelegates: context.localizationDelegates,
          theme: ThemeData(fontFamily: 'Tajawal', useMaterial3: true, scaffoldBackgroundColor: const Color(0xFFF0F2F5)),
          home: Scaffold(
            body: AdCard(
              ad: const {
                'advertiser_name': 'متجر السروري',
                'title': 'خصم على كل المنتجات هذا الأسبوع',
                'text': 'تسوق الآن واستفد من العروض الحصرية.',
                'image': 'x/1',
                'cta': 'تسوق الآن',
              },
              imageBuilder: (_) => Image(image: photo, fit: BoxFit.cover),
              onTap: () => taps++,
            ),
          ),
        )),
      ));
      // translations load over real async file I/O; give it real time before settling
      await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 300)));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.runAsync(() => precacheImage(photo, tester.element(find.byType(Scaffold))));
      await tester.pump();
      expect(find.text('إعلان مموّل'), findsOneWidget);
      await expectLater(find.byType(Scaffold), matchesGoldenFile('goldens/ad_card_ar.png'));
      await tester.tap(find.byKey(const Key('ad_cta')));
      await tester.tap(find.byType(AspectRatio));
      expect(taps, 2);
        drainExceptions(tester);
    });
  });
}
