import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/common/themes.dart' show appTheme;
import 'package:alsrori_app/screens/packages/packages_screen.dart';
import 'package:alsrori_app/utilities/packages_api.dart';

import 'support/app_fonts.dart';
import 'support/material_font.dart';

/// The packages screen as a phone draws it: the plans the site lists, in the app's own theme.
class _Disk extends AssetLoader {
  const _Disk();
  @override
  Future<Map<String, dynamic>?> load(String path, Locale locale) async {
    final code = (locale.countryCode == null || locale.countryCode!.isEmpty)
        ? locale.languageCode
        : '${locale.languageCode}-${locale.countryCode}';
    final raw = await File('$path/$code.json').readAsString();
    return Map<String, dynamic>.from(jsonDecode(raw) as Map);
  }
}

Map<String, dynamic> _plans({bool subscribed = false}) => {
      'statusCode': 200,
      'body': {
        'status': 'success',
        'data': {
          'packages_enabled': 1,
          'wallet_payment_enabled': 1,
          'wallet_enabled': 1,
          'pin_set': 1,
          'balance': '150.00',
          'balance_formatted': '150.00 ج.م',
          'current': subscribed
              ? {'package_id': '3', 'name': 'برو', 'expires_at': '2027-01-22 13:00:00', 'days_left': 30}
              : null,
          'packages': [
            {
              'package_id': '3',
              'name': 'باقة برو',
              'price': 50,
              'price_formatted': '50.00 ج.م',
              'color': '#00A3FF',
              'period_label': 'شهرياً',
              'description': 'باقة للمحتوى الاحترافي',
              'features': {
                'allowed_products': 5,
                'ads_free': true,
                'boost_posts': 3,
                'verification_badge_enabled': true,
                'free_points': 100,
              },
            },
            {
              'package_id': '7',
              'name': 'باقة بيزك',
              'price': 10,
              'price_formatted': '10.00 ج.م',
              'color': '#7C4DFF',
              'period_label': 'شهرياً',
              'features': {'allowed_products': 1, 'ads_free': false},
            },
          ],
        }
      }
    };

Future<void> _shoot(WidgetTester t, String file,
    {bool subscribed = false,
    bool allowed = true,
    bool keepShadows = false,
    Map<String, dynamic>? status,
    Map<String, dynamic>? plans}) async {
  debugDisableShadows = false;
  addTearDown(() => debugDisableShadows = true);
  packagesRequest = () async => plans ?? _plans(subscribed: subscribed);
  packagesStatusRequest = () async =>
      status ?? {'statusCode': 200, 'body': {'status': 'success', 'data': {}}};
  packagePurchaseAllowed = () => allowed;
  t.view.physicalSize = const Size(824, 1600);
  t.view.devicePixelRatio = 2.0;
  addTearDown(t.view.reset);
  await t.pumpWidget(ProviderScope(
    child: EasyLocalization(
      supportedLocales: const [Locale('ar', 'SA')],
      path: 'assets/translations',
      assetLoader: const _Disk(),
      fallbackLocale: const Locale('ar', 'SA'),
      startLocale: const Locale('ar', 'SA'),
      child: Builder(builder: (context) {
        return RepaintBoundary(
            key: const ValueKey('root'),
            child: MaterialApp(
          locale: context.locale,
          supportedLocales: context.supportedLocales,
          localizationsDelegates: context.localizationDelegates,
          theme: appTheme(isDark: false, context: context),
          debugShowCheckedModeBanner: false,
              home: const RepaintBoundary(
                  key: ValueKey('frame'), child: PackagesScreen()),
            ));
      }),
    ),
  ));
  for (var i = 0; i < 40 && find.byKey(const ValueKey('package_3')).evaluate().isEmpty; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await t.pump(const Duration(milliseconds: 50));
  }
  await t.pump(const Duration(milliseconds: 120));
  final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('frame')));
  await t.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 2.0);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    await File('/downloads/$file').writeAsBytes(bytes!.buffer.asUint8List());
  });
  /* the framework checks this before the test ends, so it is put back here, not in a teardown.
     A caller that draws more after the capture keeps real shadows until it is done. */
  if (!keepShadows) debugDisableShadows = true;
}

void main() {
  setUpAll(() async {
    await loadAppFonts();
    await loadIconFont();
    SharedPreferences.setMockInitialValues({'x-lang': 'ar'});
    await EasyLocalization.ensureInitialized();
  });

  testWidgets('the packages screen frame', (t) async {
    await _shoot(t, 'packages_android.png');
    expect(find.byKey(const ValueKey('package_3')), findsOneWidget);
  });

  testWidgets('the packages screen on iOS', (t) async {
    await _shoot(t, 'packages_ios.png', allowed: false);
    expect(find.byKey(const ValueKey('packages_ios_note')), findsOneWidget);
  });

  testWidgets('the packages screen with a subscription on', (t) async {
    await _shoot(t, 'packages_current.png', subscribed: true);
    expect(find.byKey(const ValueKey('packages_current')), findsOneWidget);
  });

  testWidgets('a request waiting for the administration', (t) async {
    /* the plan carrying the request turns its own button off; the other plan stays */
    final pendingPlans = _plans();
    final data = pendingPlans['body']['data'] as Map<String, dynamic>;
    (data['packages'] as List).first['request'] = {'request_id': 12, 'status': 'pending'};
    await _shoot(t, 'packages_pending.png', plans: pendingPlans, status: {
      'statusCode': 200,
      'body': {
        'status': 'success',
        'data': {
          'subscribed': 0,
          'pending_request': {
            'request_id': 12,
            'status': 'pending',
            'package_id': '3',
            'package_name': 'باقة برو',
            'price_formatted': '50.00 ج.م',
            'requested_at': '2026-12-23 14:00:00',
          }
        }
      }
    });
    expect(find.byKey(const ValueKey('packages_pending')), findsOneWidget);
  });

  testWidgets('the confirmation a person reads before paying', (t) async {
    await _shoot(t, 'packages_android.png', keepShadows: true);
    await t.tap(find.byKey(const ValueKey('package_subscribe_3')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const ValueKey('gift_pin_field')), '12345678');
    await t.tap(find.byKey(const ValueKey('gift_pin_submit')));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('package_confirm')), findsOneWidget);
    final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('root')));
    await t.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2.0);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await File('/downloads/packages_confirm.png').writeAsBytes(bytes!.buffer.asUint8List());
    });
    debugDisableShadows = true;
  });
}
