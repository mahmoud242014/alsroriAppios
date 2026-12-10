import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:network_image_mock/network_image_mock.dart';

import 'package:alsrori_app/widgets/family_badge.dart';
import 'package:alsrori_app/widgets/post_card.dart';

/// The feed payload exactly as the site now sends it: the author's blue tick and
/// the family flag, both on the post object.
Map<String, dynamic> _post({
  dynamic verified = '1',
  dynamic family = 1,
}) =>
    {
      'post_id': '77',
      'post_type': 'text',
      'privacy': 'public',
      'time': DateTime.now()
          .toUtc()
          .subtract(const Duration(hours: 2))
          .toString()
          .split('.')
          .first,
      'text_plain': 'منشور من عائلة السروري',
      'post_author_id': '12',
      'post_author_name': 'Baleegh Alsrori',
      'post_author_picture': 'https://example.com/avatar.jpg',
      'post_author_verified': verified,
      'post_author_family_verified': family,
      'reactions_total_count': 3,
      'comments': '0',
      'shares': '0',
      'photos': const [],
    };

Future<void> _pump(WidgetTester t, Map<String, dynamic> post) async {
  t.view.physicalSize = const Size(1080, 2220);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
  await mockNetworkImagesFor(() async {
    await t.pumpWidget(ProviderScope(
      child: MaterialApp(
        home: Scaffold(
          body: ListView(children: [PostCard(post: post)]),
        ),
      ),
    ));
    await t.pump(const Duration(milliseconds: 50));
  });
}

void main() {
  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => Directory.systemTemp.createTempSync().path,
    );
  });

  tearDown(() => familyBadgesAllowed.value = true);

  testWidgets('feed post header draws the A, the name, then the blue tick',
      (tester) async {
    await _pump(tester, _post());

    // The header row is where the author's name and its marks are drawn.
    final header = find
        .ancestor(
            of: find.text('Baleegh Alsrori'), matching: find.byType(Row))
        .first;
    expect(header, findsOneWidget);

    final badge =
        find.descendant(of: header, matching: find.byType(FamilyBadge));
    final tick =
        find.descendant(of: header, matching: find.byIcon(Icons.verified));
    expect(badge, findsOneWidget, reason: 'the A must sit next to the name');
    expect(tick, findsOneWidget, reason: 'the blue tick must still be there');

    // The site's order: the A, then the name, then the check, all on the name's line.
    final nameRect = tester.getRect(find.text('Baleegh Alsrori'));
    final badgeRect = tester.getRect(badge);
    final tickRect = tester.getRect(tick);
    expect(badgeRect.right, lessThanOrEqualTo(nameRect.left + 1),
        reason: 'the A sits before the name');
    expect(tickRect.left, greaterThanOrEqualTo(nameRect.right - 1),
        reason: 'the check sits after the name');
    expect((badgeRect.center.dy - nameRect.center.dy).abs(), lessThan(4));
    expect((tickRect.center.dy - nameRect.center.dy).abs(), lessThan(4));
  });

  testWidgets('a payload without the family flag draws the tick alone',
      (tester) async {
    await _pump(tester, _post(family: 0));
    expect(find.byType(FamilyBadge), findsNothing);
    expect(find.byIcon(Icons.verified), findsOneWidget);
  });

  testWidgets('a payload with neither flag draws no mark at all',
      (tester) async {
    await _pump(tester, _post(verified: '0', family: 0));
    expect(find.byType(FamilyBadge), findsNothing);
    expect(find.byIcon(Icons.verified), findsNothing);
  });

  testWidgets('badges_visible 0 keeps the tick and drops the A', (tester) async {
    familyBadgesAllowed.value = false;
    await _pump(tester, _post());
    expect(find.byType(FamilyBadge), findsNothing);
    expect(find.byIcon(Icons.verified), findsOneWidget);
  });
}
