import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/utilities/profile_about.dart';
import 'package:alsrori_app/widgets/profile_sections.dart';
import 'package:alsrori_app/widgets/profile_tab_row.dart';

/// What these prove: the rows he asked for are on the screen, a section with nothing in it draws
/// nothing, the owner's pencil and the footer's Edit profile never reach a visitor, and Memories is
/// a tab that opens nothing.
///
/// The words come from a map the test owns rather than from the Arabic bundle: a widget test cannot
/// wait for that bundle, and what matters here is which word a row asks for. The Arabic itself is
/// proved against the bundle file in the last test, so the two together cover the sentence he sees.
String _t(String key) => 'ar:$key';

Widget _host(Widget child) => MaterialApp(
      home: Scaffold(body: SingleChildScrollView(child: child)),
    );

const _workOnly = ProfileAbout(
  userId: 7,
  visible: AboutVisibility(work: true),
  about: AboutFields(workTitle: 'مصمم ويب', workPlace: 'شركة النيل'),
);

/// A profile whose details are all visible and filled, for the owner-only controls.
const _full = ProfileAbout(
  userId: 7,
  visible: AboutVisibility(
      gender: true,
      birthday: true,
      relationship: true,
      work: true,
      education: true,
      location: true,
      website: true,
      social: true),
  about: AboutFields(
    gender: 'ذكر',
    birthdayDate: '21 نوفمبر',
    relationshipLabel: 'أعزب',
    workTitle: 'مصمم ويب',
    workPlace: 'شركة النيل',
    locationCity: 'الهرم، الجيزة',
    educationSchool: 'جامعة القاهرة',
    website: 'alsrori.com',
    social: {'instagram': '@mahmoud_3li'},
  ),
);

void main() {
  testWidgets('the shared-friends row is absent when there are none', (t) async {
    await t.pumpWidget(_host(const ProfileMutualFriendsRow(count: 0, translate: _t)));
    expect(find.byKey(const ValueKey('profile-mutual-row')), findsNothing);
  });

  testWidgets('the shared-friends row counts in Arabic digits and the right plural', (t) async {
    await t.pumpWidget(
        _host(const ProfileMutualFriendsRow(count: 7, avatars: ['a', 'b', 'c'], translate: _t)));
    final text = t.widget<Text>(find.byKey(const ValueKey('profile-mutual-text'))).data!;
    expect(text, '٧ ar:mutual friends few');
  });

  testWidgets('a section with nothing in it draws nothing', (t) async {
    await t.pumpWidget(_host(Column(
        children: profileDetailSections(about: _workOnly, mine: false, translate: _t))));
    expect(find.byKey(const ValueKey('profile-section-work')), findsOneWidget);
    expect(find.byKey(const ValueKey('profile-section-personal')), findsNothing);
    expect(find.byKey(const ValueKey('profile-section-links')), findsNothing);
    expect(find.byKey(const ValueKey('profile-section-contact')), findsNothing);
  });

  testWidgets('the owner gets the pencil, a visitor does not', (t) async {
    await t.pumpWidget(_host(Column(
        children: profileDetailSections(
            about: _full, mine: true, onEditPersonal: () {}, translate: _t))));
    expect(find.byKey(const ValueKey('profile-section-edit-personal')), findsOneWidget);

    await t.pumpWidget(_host(Column(
        children: profileDetailSections(about: _full, mine: false, translate: _t))));
    expect(find.byKey(const ValueKey('profile-section-edit-personal')), findsNothing,
        reason: 'a visitor never sees the pencil');
  });

  testWidgets('the footer shows the privacy line to everyone and Edit profile to the owner only',
      (t) async {
    await t.pumpWidget(_host(const ProfileFooter(mine: false, translate: _t)));
    expect(find.byKey(const ValueKey('profile-footer-privacy')), findsOneWidget);
    expect(find.byKey(const ValueKey('profile-footer-edit')), findsNothing);

    await t.pumpWidget(_host(ProfileFooter(mine: true, onEdit: () {}, translate: _t)));
    expect(find.byKey(const ValueKey('profile-footer-edit')), findsOneWidget);
  });

  testWidgets('the tab row carries his five tabs and reports Memories without opening anything',
      (t) async {
    final tapped = <String>[];
    await t.pumpWidget(_host(ProfileTabRow(active: 'all', onSelect: tapped.add, translate: _t)));

    for (final v in ['all', 'reels', 'photos', 'memories', 'events']) {
      expect(find.byKey(ValueKey('profile-tab-$v')), findsOneWidget, reason: 'tab $v');
    }
    await t.tap(find.byKey(const ValueKey('profile-tab-memories')));
    await t.pump();
    expect(tapped, ['memories']);
    expect(find.byType(Navigator), findsOneWidget,
        reason: 'the row itself opens nothing; the screen decides');
  });

  test('the words these rows ask for are Arabic in the bundle', () {
    final ar = jsonDecode(File('assets/translations/ar-SA.json').readAsStringSync())
        as Map<String, dynamic>;
    for (final key in [
      'Personal details',
      'Links',
      'Work',
      'Contact info',
      'See more',
      'All posts',
      'Highlights',
      'Edit profile',
      'Privacy',
      'Public',
      'Reels',
      'Memories',
      'mutual friend one',
      'mutual friends few',
      'mutual friends many',
    ]) {
      final value = ar[key];
      expect(value, isA<String>(), reason: 'the bundle is missing $key');
      expect(RegExp(r'[A-Za-z]').hasMatch(value as String), isFalse,
          reason: '$key still reads as English: $value');
    }
  });
}
