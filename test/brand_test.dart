import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/screens/loading/loading_screen.dart';
import 'package:alsrori_app/widgets/brand_logo.dart';

void main() {
  testWidgets('loading screen shows the site logo', (tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const LoadingScreen());
    await tester.runAsync(() async {
      final ctx = tester.element(find.byType(BrandLogo));
      await precacheImage(const AssetImage(BrandLogo.assetPath), ctx);
    });
    await tester.pump(const Duration(milliseconds: 700));
    expect(find.byType(BrandLogo), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/loading.png'));
  });
}
