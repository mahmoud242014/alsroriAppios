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
import 'package:alsrori_app/utilities/push/push_registration.dart';
import 'package:alsrori_app/utilities/push/push_service.dart';

class _U extends UserNotifier {
  @override
  Map<String, dynamic> build() => {
        'user_id': '1',
        'user_name': 'sample.user',
        'user_fullname': 'Sample User',
        'user_picture': 'https://example.com/a.jpg',
        'user_picture_default': '1',
        'user_live_messages_counter': '0',
      };
}

/// A refused notification permission used to be silent: the app asked once and then said nothing,
/// so it looked like the feature did not exist. The settings row states it plainly.
class _Push implements PushService {
  _Push(this.granted);
  final bool granted;
  @override
  bool get isConfigured => true;
  @override
  bool get isStarted => true;
  @override
  Future<bool> hasPermission() async => granted;
  @override
  Future<void> start() async {}
  @override
  Future<bool> requestPermission() async => granted;
  @override
  Future<String?> deviceId() async => granted ? 'dev' : null;
  @override
  Future<void> signOut() async {}
  @override
  void onTap(PushMessageHandler handler) {}
  @override
  void onForeground(PushMessageHandler handler) {}
  @override
  void onSubscriptionChange(void Function(String? id) handler) {}
}

Future<void> pumpSettings(WidgetTester t) async {
  t.view.physicalSize = const Size(900, 2600);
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
}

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

  testWidgets('the row says the site does not have this device yet', (t) async {
    pushService = _Push(true);
    pushRegistrationState.value = PushRegistrationState.failed;
    await pumpSettings(t);
    await t.scrollUntilVisible(find.byKey(const Key('group_settings')), 200,
        scrollable: find.byType(Scrollable).first);
    await t.tap(find.byKey(const Key('group_settings')));
    await t.pump(const Duration(milliseconds: 400));
    await t.scrollUntilVisible(find.byKey(const Key('row_device_notifications')), 200,
        scrollable: find.byType(Scrollable).first);
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    final tile = t.widget<ListTile>(
        find.byKey(const Key('row_device_notifications')));
    expect((tile.subtitle as Text).data,
        'The site does not have this device yet. Tap to try again.',
        reason: 'a write that failed is said out loud, not left in a log');
  });
}
