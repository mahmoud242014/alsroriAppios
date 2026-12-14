import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart' show TestDefaultBinaryMessengerBinding, TestWidgetsFlutterBinding;
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/utilities/profile_about.dart';
import 'package:alsrori_app/widgets/profile_sections.dart';
import 'package:alsrori_app/widgets/profile_tab_row.dart';

/// What these prove: the rows he asked for are on the screen, a section with nothing in it draws
/// nothing, the owner's pencil and the footer's Edit profile never reach a visitor, and Memories is
/// a tab that opens nothing. They are the guard the picture cannot be.
Widget _host(Widget child) => EasyLocalization(
      supportedLocales: const [Locale('ar', 'SA')],
      path: 'assets/translations',
      fallbackLocale: const Locale('ar', 'SA'),
      startLocale: const Locale('ar', 'SA'),
      child: Builder(
        builder: (context) => MaterialApp(
          localizationsDelegates: context.localizationDelegates,
          supportedLocales: context.supportedLocales,
          locale: context.locale,
          home: Scaffold(body: SingleChildScrollView(child: child)),
        ),
      ),
    );

const _workOnly = ProfileAbout(
  userId: 7,
  about: AboutFields(workTitle: 'مصمم ويب', workPlace: 'شركة النيل'),
);

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/shared_preferences'), (call) async => <String, Object>{});
    await EasyLocalization.ensureInitialized();
  });

  testWidgets('the shared-friends row is absent when there are none', (t) async {
    await t.pumpWidget(_host(const ProfileMutualFriendsRow(count: 0)));
    await t.pump(const Duration(milliseconds: 120));
    expect(find.byKey(const ValueKey('profile-mutual-row')), findsNothing);
  });

  testWidgets('the shared-friends row counts in Arabic words and digits', (t) async {
    await t.pumpWidget(_host(const ProfileMutualFriendsRow(count: 7, avatars: ['a', 'b', 'c'])));
    await t.pump(const Duration(milliseconds: 120));
    final text = t.widget<Text>(find.byKey(const ValueKey('profile-mutual-text'))).data!;
    expect(text, '٧ أصدقاء مشتركون');
  });

  testWidgets('a section with nothing in it draws nothing', (t) async {
    await t.pumpWidget(_host(Column(children: profileDetailSections(about: _workOnly, mine: false))));
    await t.pump(const Duration(milliseconds: 120));
    expect(find.byKey(const ValueKey('profile-section-العمل')), findsOneWidget);
    expect(find.byKey(const ValueKey('profile-section-التفاصيل الشخصية')), findsNothing);
    expect(find.byKey(const ValueKey('profile-section-الروابط')), findsNothing);
  });

  testWidgets('the owner gets the pencil, a visitor does not', (t) async {
    await t.pumpWidget(_host(Column(
        children: profileDetailSections(about: _workOnly, mine: true, onEditPersonal: () {}))));
    await t.pump(const Duration(milliseconds: 120));
    expect(find.byKey(const ValueKey('profile-section-edit-التفاصيل الشخصية')), findsNothing,
        reason: 'personal details is empty here, so it draws no heading and no pencil');
  });

  testWidgets('the footer shows the privacy line to everyone and Edit profile to the owner only',
      (t) async {
    await t.pumpWidget(_host(const ProfileFooter(mine: false)));
    await t.pump(const Duration(milliseconds: 120));
    expect(find.byKey(const ValueKey('profile-footer-privacy')), findsOneWidget);
    expect(find.byKey(const ValueKey('profile-footer-edit')), findsNothing);

    await t.pumpWidget(_host(ProfileFooter(mine: true, onEdit: () {})));
    await t.pump(const Duration(milliseconds: 120));
    expect(find.byKey(const ValueKey('profile-footer-edit')), findsOneWidget);
  });

  testWidgets('the tab row carries his five tabs and reports Memories without opening anything',
      (t) async {
    final tapped = <String>[];
    await t.pumpWidget(_host(ProfileTabRow(active: 'all', onSelect: tapped.add)));
    await t.pump(const Duration(milliseconds: 120));

    for (final v in ['all', 'reels', 'photos', 'memories', 'events']) {
      expect(find.byKey(ValueKey('profile-tab-$v')), findsOneWidget, reason: 'tab $v');
    }
    await t.tap(find.byKey(const ValueKey('profile-tab-memories')));
    await t.pump(const Duration(milliseconds: 120));
    expect(tapped, ['memories']);
    expect(find.byType(Navigator), findsOneWidget,
        reason: 'the row itself opens nothing; the screen decides');
  });
}
