import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:network_image_mock/network_image_mock.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/screens/feed/review_sheet.dart';
import 'package:alsrori_app/widgets/post_card.dart';
import 'package:alsrori_app/utilities/dock_metrics.dart';

/// The rating surfaces use the site's own Arabic words (تقييم / التقييمات), not the
/// "مراجعة" that the wallet and tips confirm buttons use, and the sheet is laid out
/// above the floating dock instead of on top of it.
Map<String, dynamic> _post() => {
      'post_id': '77',
      'post_type': 'text',
      'privacy': 'public',
      'time': DateTime.now()
          .toUtc()
          .subtract(const Duration(hours: 2))
          .toString()
          .split('.')
          .first,
      'text_plain': 'منشور من عائلة السروري',
      'post_author_id': '12',
      'post_author_name': 'Baleegh Alsrori',
      'post_author_picture': 'https://example.com/avatar.jpg',
      'post_author_verified': '1',
      'post_author_family_verified': 1,
      'reactions_total_count': 3,
      'reviews_count': 2,
      'comments': '0',
      'shares': '0',
      'photos': const [],
    };

Future<void> _pump(WidgetTester t) async {
  t.view.physicalSize = const Size(1080, 2220);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
  await mockNetworkImagesFor(() async {
    await t.pumpWidget(EasyLocalization(
      supportedLocales: const [Locale('ar', 'SA')],
      path: 'assets/translations',
      fallbackLocale: const Locale('ar', 'SA'),
      startLocale: const Locale('ar', 'SA'),
      child: Builder(
          builder: (context) => ProviderScope(
              child: MaterialApp(
                locale: context.locale,
                supportedLocales: context.supportedLocales,
                localizationsDelegates: context.localizationDelegates,
                home: Scaffold(
                    body: ListView(children: [PostCard(post: _post())])),
              ))),
    ));
    /* translations load over real async file I/O */
    await t.runAsync(() => Future.delayed(const Duration(milliseconds: 300)));
    await t.pump(const Duration(milliseconds: 50));
  });
}

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    TestWidgetsFlutterBinding.ensureInitialized();
    await EasyLocalization.ensureInitialized();
  });

  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => Directory.systemTemp.createTempSync().path,
    );
  });

  testWidgets('the rating surfaces use تقييم and the sheet clears the dock',
      (t) async {
    reviewApi = (endpoint, {method = 'GET', body, query}) async => {
          'statusCode': 200,
          'body': {
            'status': 'success',
            'data': {
              'enabled': 1,
              'can_review': 1,
              'is_author': 0,
              'reviews_count': 2,
              'rate': '4.5',
              'my_review': <String, dynamic>{},
            }
          }
        };
    await _pump(t);

    /* 1. the words: the site renders this action as تقييم, and مراجعة is the wallet
       and tips confirm word, so it must not appear on a post. */
    final button = find.byKey(const Key('post_review_button'));
    expect(button, findsOneWidget);
    expect(find.descendant(of: button, matching: find.text('تقييم')),
        findsOneWidget,
        reason: 'the site renders this action as تقييم');
    expect(find.text('مراجعة'), findsNothing,
        reason: 'مراجعة belongs to the wallet and tips confirm buttons only');
    expect(find.textContaining('التقييمات'), findsWidgets,
        reason: "the count label uses the site's word too");

    /* 2. the layering: the sheet keeps the dock's height clear under it. */
    await t.ensureVisible(button);
    await t.tap(button);
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));

    final height = t.view.physicalSize.height / t.view.devicePixelRatio;
    final sheet = t.getRect(find.byType(ReviewSheet));
    expect(sheet.bottom, closeTo(height - kDockBarHeight, 1),
        reason: "the dock's height stays clear under the sheet");
    expect(find.byKey(const Key('review_sheet_surface')), findsOneWidget);
    /* the site answers 200 now, so the form is there instead of the error line */
    expect(find.byKey(const Key('review_submit')), findsOneWidget);
    expect(find.byKey(const Key('review_err')), findsNothing);
  });
}
