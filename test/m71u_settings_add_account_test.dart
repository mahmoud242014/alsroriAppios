import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:network_image_mock/network_image_mock.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/providers/system_provider.dart';
import 'package:alsrori_app/providers/user_provider.dart';
import 'package:alsrori_app/screens/settings/settings_screen.dart';

class _U extends UserNotifier {
  @override
  Map<String, dynamic> build() => {
        'user_id': '1',
        'user_name': 'sample.user',
        'user_fullname': 'Sample User',
        'user_picture': 'https://example.com/a.jpg',
        'user_picture_default': '0',
        'user_live_messages_counter': '0',
      };
}

/// Adding another account belongs on the settings screen beside the account name, not only
/// inside the switcher sheet.
void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    TestWidgetsFlutterBinding.ensureInitialized();
    await EasyLocalization.ensureInitialized();
    final root =
        '${Platform.environment['HOME']}/alsrori/flutter335/bin/cache/artifacts/material_fonts';
    Future<ByteData> bd(String f) async =>
        ByteData.sublistView(await File('$root/$f').readAsBytes());
    await (FontLoader('Roboto')..addFont(bd('Roboto-Regular.ttf'))).load();
    await (FontLoader('MaterialIcons')..addFont(bd('MaterialIcons-Regular.otf'))).load();
  });

  testWidgets('the account card carries an add-account control', (t) async {
    t.view.physicalSize = const Size(900, 2000);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);
    await mockNetworkImagesFor(() async {
      await t.pumpWidget(EasyLocalization(
        supportedLocales: const [Locale('en', 'US')],
        path: 'assets/translations',
        fallbackLocale: const Locale('en', 'US'),
        startLocale: const Locale('en', 'US'),
        child: ProviderScope(
          overrides: [
            userProvider.overrideWith(() => _U()),
            systemProvider.overrideWith((ref) => {'system_uploads': 'u'}),
          ],
          child: Builder(
            builder: (context) => MaterialApp(
              locale: context.locale,
              supportedLocales: context.supportedLocales,
              localizationsDelegates: context.localizationDelegates,
              home: const SettingsScreen(),
            ),
          ),
        ),
      ));
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 300)));
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
    });
    expect(find.byKey(const Key('account_card')), findsOneWidget);
    expect(find.byKey(const Key('add_account_card')), findsOneWidget);
    final card = find.byKey(const Key('account_card'));
    expect(find.descendant(of: card, matching: find.byKey(const Key('add_account_card'))),
        findsOneWidget,
        reason: 'it sits in the account card, beside the name');
    expect(find.descendant(of: card, matching: find.byIcon(Icons.person_add_alt_1)),
        findsOneWidget);
    /* the delete-picture control is still there: adding an account does not take it away */
    expect(find.byKey(const Key('delete_picture')), findsOneWidget);
  });
}
