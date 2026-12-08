import 'dart:convert';
import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/providers/system_provider.dart';
import 'package:alsrori_app/utilities/language_flag.dart';
import 'package:alsrori_app/widgets/language_selection_dialog.dart';

/// The Arabic language row shows Egypt's flag; the code stays ar_SA and every other
/// language keeps the site's own image.
class _DiskAssetLoader extends AssetLoader {
  const _DiskAssetLoader();

  @override
  Future<Map<String, dynamic>?> load(String path, Locale locale) async {
    final code = (locale.countryCode == null || locale.countryCode!.isEmpty)
        ? locale.languageCode
        : '${locale.languageCode}-${locale.countryCode}';
    final raw = await File('$path/$code.json').readAsString();
    return Map<String, dynamic>.from(jsonDecode(raw) as Map);
  }
}

/// Only the Arabic row is pumped: the other languages keep the site's own image,
/// which needs the network, and that branch is asserted on the widget type below.
const _system = {
  'languages': {
    'ar_SA': {'code': 'ar_SA', 'title': 'العربية', 'flag': 'https://alsrori.com/flags/sa.png'},
  }
};

Future<void> _pumpDialog(WidgetTester t) async {
  await EasyLocalization.ensureInitialized();
  await t.pumpWidget(ProviderScope(
    overrides: [systemProvider.overrideWithValue(_system)],
    child: EasyLocalization(
      supportedLocales: const [Locale('ar', 'SA')],
      path: 'assets/translations',
      assetLoader: const _DiskAssetLoader(),
      fallbackLocale: const Locale('ar', 'SA'),
      startLocale: const Locale('ar', 'SA'),
      child: Builder(
        builder: (context) => MaterialApp(
          locale: context.locale,
          supportedLocales: context.supportedLocales,
          localizationsDelegates: context.localizationDelegates,
          theme: ThemeData(brightness: Brightness.dark, fontFamily: 'Tajawal', useMaterial3: true),
          debugShowCheckedModeBanner: false,
          home: const Scaffold(body: Center(child: LanguageSelectionDialog())),
        ),
      ),
    ),
  ));
  for (var i = 0; i < 20; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await t.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('only the Arabic code counts as Arabic', () {
    expect(isArabicLanguage({'code': 'ar_SA'}), isTrue);
    expect(isArabicLanguage({'code': 'ar'}), isTrue);
    expect(isArabicLanguage({'code': 'en_US'}), isFalse);
    expect(isArabicLanguage({'code': 'arq_EG'}), isFalse,
        reason: 'a different language that merely starts with ar is not Arabic');
    expect(isArabicLanguage({}), isFalse);
  });

  test('a non-Arabic language keeps the site image widget', () {
    final w = languageFlag({'code': 'en_US', 'flag': 'https://alsrori.com/flags/us.png'});
    expect(w, isA<CachedNetworkImage>(),
        reason: 'only Arabic changes; English still loads the site flag');
    expect((w as CachedNetworkImage).imageUrl, 'https://alsrori.com/flags/us.png');
  });

  testWidgets('the Arabic row shows Egypt and keeps its code', (t) async {
    t.view.physicalSize = const Size(360, 700);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);
    await _pumpDialog(t);

    expect(find.byKey(const Key('language_flag_ar')), findsOneWidget,
        reason: 'the Arabic row draws the bundled Egypt flag');
    expect(find.byType(SvgPicture), findsOneWidget);
    expect(find.text('العربية'), findsOneWidget);

    await expectLater(find.byType(MaterialApp),
        matchesGoldenFile('goldens/m71u_language_flag_360.png'));
  });
}
