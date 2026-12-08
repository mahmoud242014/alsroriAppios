import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/screens/main/main_screen.dart';

/// The avatar in the floating menu opens the person's own profile; a long press opens the
/// accounts sheet, where another account can be added.
void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    TestWidgetsFlutterBinding.ensureInitialized();
  });

  Future<void> pumpDock(WidgetTester t,
      {required VoidCallback onAccountPress,
      required VoidCallback onAccountLongPress,
      required void Function(DockItem) onSelect}) async {
    t.view.physicalSize = const Size(900, 1400);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);
    await t.pumpWidget(EasyLocalization(
      supportedLocales: const [Locale('en', 'US')],
      path: 'assets/translations',
      fallbackLocale: const Locale('en', 'US'),
      startLocale: const Locale('en', 'US'),
      child: Builder(
        builder: (context) => MaterialApp(
          locale: context.locale,
          supportedLocales: context.supportedLocales,
          localizationsDelegates: context.localizationDelegates,
          home: Scaffold(
            body: Align(
              alignment: Alignment.bottomCenter,
              child: FloatingDock(
                activeIndex: 0,
                avatarUrl: null,
                onSelect: onSelect,
                onAccountPress: onAccountPress,
                onAccountLongPress: onAccountLongPress,
                messagesCounter: '0',
                notificationsCounter: '0',
              ),
            ),
          ),
        ),
      ),
    ));
    await t.runAsync(() => Future.delayed(const Duration(milliseconds: 200)));
    await t.pump();
    await t.pump(const Duration(milliseconds: 200));
  }

  testWidgets('a tap on the avatar opens the profile, a long press the accounts sheet',
      (t) async {
    var pressed = 0;
    var held = 0;
    DockItem? selected;
    await pumpDock(t,
        onAccountPress: () => pressed++,
        onAccountLongPress: () => held++,
        onSelect: (i) => selected = i);

    await t.tap(find.byKey(const ValueKey('dock-account')));
    await t.pump(const Duration(milliseconds: 300));
    expect(pressed, 1);
    expect(held, 0);
    expect(selected, isNull, reason: 'it no longer drops to the settings tab');

    await t.longPress(find.byKey(const ValueKey('dock-account')));
    await t.pump(const Duration(milliseconds: 300));
    expect(held, 1);
    expect(pressed, 1, reason: 'a long press does not also open the profile');
  });
}
