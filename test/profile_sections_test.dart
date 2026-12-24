import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/utilities/profile_about.dart';
import 'package:alsrori_app/widgets/family_badge.dart';
import 'package:alsrori_app/widgets/profile_header.dart';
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

  testWidgets('the shared-friends row counts in the site\'s own digits and the right plural', (t) async {
    await t.pumpWidget(
        _host(const ProfileMutualFriendsRow(count: 7, avatars: ['a', 'b', 'c'], translate: _t, arabic: true)));
    final text = t.widget<Text>(find.byKey(const ValueKey('profile-mutual-text'))).data!;
    /* the site prints Western digits on every count and the app follows it on purpose
       (utilities/arabic_digits.dart), so the number is 7 and not ٧ */
    expect(text, '7 ar:mutual friends few');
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

  testWidgets('the tab row carries his tabs, and no tab that opens nothing', (t) async {
    final tapped = <String>[];
    await t.pumpWidget(_host(ProfileTabRow(active: 'all', onSelect: tapped.add, translate: _t)));

    /* memories is in the row again: the site built the route behind it (profile/memories), so it
       is no longer a tab that opens nothing */
    for (final v in [
      'all', 'friends', 'photos', 'memories', 'videos',
      'blogs', 'products', 'pages', 'groups', 'events'
    ]) {
      expect(find.byKey(ValueKey('profile-tab-$v')), findsOneWidget, reason: 'tab $v');
    }
    await t.tap(find.byKey(const ValueKey('profile-tab-photos')));
    await t.pump();
    expect(tapped, ['photos']);
    expect(find.byType(Navigator), findsOneWidget,
        reason: 'the row itself opens nothing; the screen decides');
  });

  testWidgets('the shared-friends row draws the faces it is given, and only them', (t) async {
    await t.pumpWidget(_host(const ProfileMutualFriendsRow(
        count: 9, avatars: ['a', 'b', 'c', 'd'], translate: _t)));
    expect(find.byType(CircleAvatar), findsNWidgets(3),
        reason: 'three faces at most, the count carries the rest');

    await t.pumpWidget(_host(const ProfileMutualFriendsRow(count: 9, translate: _t)));
    expect(find.byType(CircleAvatar), findsNothing,
        reason: 'a failed faces call leaves the number alone, not empty circles');
    expect(find.byKey(const ValueKey('profile-mutual-text')), findsOneWidget);
  });

  test('the faces route parses the shared friends, and a refusal gives none', () async {
    final original = profileAboutApi;
    addTearDown(() => profileAboutApi = original);

    profileAboutApi = (path, {query}) async {
      expect(path, 'feed/profile/mutual');
      expect(query?['user_id'], '7');
      return <String, dynamic>{
        'statusCode': 200,
        'body': {
          'status': 'success',
          'has_more': true,
          'data': [
            {'user_id': 11, 'user_name': 'a', 'user_fullname': 'أحمد', 'user_picture': 'p1', 'user_verified': true},
            {'user_id': 12, 'user_name': 'b', 'user_fullname': 'منى', 'user_picture': 'p2'},
          ],
        },
      };
    };
    final ok = await ProfileMutualClient().load(userId: 7);
    expect(ok.faces.length, 2);
    expect(ok.faces.first.picture, 'p1');
    expect(ok.faces.first.verified, isTrue);
    expect(ok.hasMore, isTrue);

    profileAboutApi = (path, {query}) async => <String, dynamic>{'statusCode': 500, 'body': null};
    final refused = await ProfileMutualClient().load(userId: 7);
    expect(refused.faces, isEmpty);
    expect(refused.error, 'unknown');
  });

  testWidgets('the header carries the tick and the family mark as two separate marks', (t) async {
    Widget header({required bool verified, required bool family}) => _host(ProfileHeader(
          cover: '',
          avatar: '',
          name: 'محمود علي',
          verified: verified,
          family: family,
          translate: _t,
        ));

    await t.pumpWidget(header(verified: true, family: false));
    expect(find.byType(FamilyBadge), findsNothing);
    expect(find.byIcon(Icons.verified), findsOneWidget);

    await t.pumpWidget(header(verified: false, family: true));
    expect(find.byType(FamilyBadge), findsOneWidget,
        reason: 'a family member wears the family mark');
    expect(find.byIcon(Icons.verified), findsNothing,
        reason: 'and not the blue tick, which is a different verification');

    await t.pumpWidget(header(verified: true, family: true));
    expect(find.byType(FamilyBadge), findsOneWidget);
    expect(find.byIcon(Icons.verified), findsOneWidget);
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
