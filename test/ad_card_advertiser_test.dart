import 'dart:convert';
import 'dart:io';

import 'package:easy_localization/src/localization.dart' show Localization;
import 'package:easy_localization/src/translations.dart' show Translations;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:alsrori_app/widgets/ad_card.dart';
import 'package:alsrori_app/widgets/ad_video.dart';

/// The advertiser part of a sponsored card: the picture the mapper supplies, the verified badge,
/// tapping the advertiser without billing a click, and the ad video's sound button.
void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    TestWidgetsFlutterBinding.ensureInitialized();
    final map = jsonDecode(File('assets/translations/en-US.json').readAsStringSync()) as Map<String, dynamic>;
    Localization.load(const Locale('en', 'US'), translations: Translations(map));
    AdVideo.initTimeout = const Duration(milliseconds: 10);
  });

  Widget app(Widget child) => MaterialApp(home: Scaffold(body: child));

  testWidgets('a verified advertiser shows the badge, an unverified one does not', (t) async {
    await t.pumpWidget(app(AdCard(ad: {
      'title': 'Sale',
      'text': 'Half price',
      'advertiser_name': 'Mahmoud',
      'advertiser_verified': true,
    })));
    await t.pump();
    expect(find.byKey(const Key('ad_advertiser_verified')), findsOneWidget);
    await t.pumpWidget(app(AdCard(ad: {
      'title': 'Sale',
      'text': 'Half price',
      'advertiser_name': 'Mahmoud',
      'advertiser_verified': false,
    })));
    await t.pump();
    expect(find.byKey(const Key('ad_advertiser_verified')), findsNothing);
  });

  testWidgets('tapping the advertiser row opens them and bills no click', (t) async {
    var opened = 0;
    await t.pumpWidget(app(AdCard(ad: {
      'title': 'Sale',
      'text': 'Half price',
      'advertiser_name': 'Mahmoud',
      'advertiser_user_id': 7,
      'advertiser_user_name': 'mahmoud',
    }, onAdvertiserTap: () => opened++)));
    await t.pump();
    await t.tap(find.text('Mahmoud'));
    await t.pump();
    expect(opened, 1);
  });

  testWidgets('a card with nobody to open leaves the row untappable', (t) async {
    await t.pumpWidget(app(AdCard(ad: {'title': 'Sale', 'text': 'Half price'})));
    await t.pump();
    final tile = t.widget<ListTile>(find.byType(ListTile));
    expect(tile.onTap, isNull);
  });

  testWidgets('the ad video starts muted and the sound button flips it', (t) async {
    await t.pumpWidget(app(AdCard(ad: {
      'title': 'Sale',
      'text': 'Half price',
      'video': 'https://alsrori.com/files/2026/11/ad.mp4',
    })));
    await t.pump(const Duration(milliseconds: 20));
    expect(find.byIcon(Icons.volume_off), findsOneWidget);
    await t.tap(find.byKey(const Key('ad_sound')));
    await t.pump();
    expect(find.byIcon(Icons.volume_up), findsOneWidget);
    await t.tap(find.byKey(const Key('ad_sound')));
    await t.pump();
    expect(find.byIcon(Icons.volume_off), findsOneWidget);
  });
}
