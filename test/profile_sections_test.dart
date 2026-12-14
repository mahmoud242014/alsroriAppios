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

/// A profile whose details are all visible and filled, for the owner-only controls.
const _full = ProfileAbout(
  userId: 7,
  visible: AboutVisibility(gender: true, birthday: true, relationship: true, work: true, education: true, location: true, website: true, social: true),
  about: AboutFields(
    gender: 'ذكر',
    birthdayDate: '21 نوفمبر',
    relationshipLabel: 'أعزب',
    workTitle: 'مصمم ويب',
    workPlace: 'شركة النيل',
    locationCity: 'الهرم، الجيزة',
    educationSchool: 'جامعة القاهرة',
    website: 'alsrori.com',
    social: {'instagram': '@mahm0ud_3li'},
  ),
);

/// The bundle loads through the real asset bundle, so it needs real time: without this the tree is
/// an EasyLocalization placeholder and every assertion below finds nothing.
Future<void> _pump(WidgetTester t, Widget child) async {
  await t.pumpWidget(_host(child));
  for (var i = 0; i < 6; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
    await t.pump(const Duration(milliseconds: 120));
  }
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/shared_preferences'), (call) async => <String, Object>{});
    await EasyLocalization.ensureInitialized();
  });

  testWidgets('the shared-friends row is absent when there are none', (t) async {
    await _pump(t, const ProfileMutualFriendsRow(count: 0));
    expect(find.byKey(const ValueKey('profile-mutual-row')), findsNothing);
  });

  testWidgets('the shared-friends row counts in Arabic words and digits', (t) async {
    await _pump(t, const ProfileMutualFriendsRow(count: 7, avatars: ['a', 'b', 'c']));
    final text = t.widget<Text>(find.byKey(const ValueKey('profile-mutual-text'))).data!;
    expect(text, '٧ أصدقاء مشتركون');
  });

  testWidgets('a section with nothing in it draws nothing', (t) async {
    await _pump(t, Column(children: profileDetailSections(about: _workOnly, mine: false)));
    expect(find.byKey(const ValueKey('profile-section-work')), findsOneWidget);
    expect(find.byKey(const ValueKey('profile-section-personal')), findsNothing);
    expect(find.byKey(const ValueKey('profile-section-links')), findsNothing);
  });

  testWidgets('the owner gets the pencil, a visitor does not', (t) async {
    await _pump(
        t,
        Column(children: profileDetailSections(about: _full, mine: true, onEditPersonal: () {})));
    expect(find.byKey(const ValueKey('profile-section-edit-personal')), findsOneWidget);

    await _pump(t, Column(children: profileDetailSections(about: _full, mine: false)));
    expect(find.byKey(const ValueKey('profile-section-edit-personal')), findsNothing,
        reason: 'a visitor never sees the pencil');
  });

  testWidgets('the footer shows the privacy line to everyone and Edit profile to the owner only',
      (t) async {
    await _pump(t, const ProfileFooter(mine: false));
    expect(find.byKey(const ValueKey('profile-footer-privacy')), findsOneWidget);
    expect(find.byKey(const ValueKey('profile-footer-edit')), findsNothing);

    await _pump(t, ProfileFooter(mine: true, onEdit: () {}));
    expect(find.byKey(const ValueKey('profile-footer-edit')), findsOneWidget);
  });

  testWidgets('the tab row carries his five tabs and reports Memories without opening anything',
      (t) async {
    final tapped = <String>[];
    await _pump(t, ProfileTabRow(active: 'all', onSelect: tapped.add));

    for (final v in ['all', 'reels', 'photos', 'memories', 'events']) {
      expect(find.byKey(ValueKey('profile-tab-$v')), findsOneWidget, reason: 'tab $v');
    }
    await t.tap(find.byKey(const ValueKey('profile-tab-memories')));
    await t.pump(const Duration(milliseconds: 200));
    expect(tapped, ['memories']);
    expect(find.byType(Navigator), findsOneWidget,
        reason: 'the row itself opens nothing; the screen decides');
  });
}
