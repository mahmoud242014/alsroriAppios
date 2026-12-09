import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:alsrori_app/widgets/family_badge.dart';

void main() {
  test('the family flag is read from whichever key sits beside the blue tick',
      () {
    expect(familyFlagOf({'user_family_verified': 1}), isTrue);
    expect(familyFlagOf({'author_family_verified': '1'}), isTrue);
    expect(familyFlagOf({'post_author_family_verified': true}), isTrue);
    expect(familyFlagOf({'user_family_verified': 0}), isFalse);
    expect(familyFlagOf({'user_verified': 1}), isFalse);
    expect(familyFlagOf(null), isFalse);
  });

  test('badges_visible 0 hides every badge; a missing flag keeps them', () {
    expect(familyBadgesVisible({'badges_visible': 0}), isFalse);
    expect(familyBadgesVisible({'badges_visible': 1}), isTrue);
    expect(familyBadgesVisible(const {}), isTrue);
  });

  test('enabled 0 closes the request screens and hides nothing that was earned',
      () {
    expect(familyRequestsOpen({'enabled': 0}), isFalse);
    expect(familyRequestsOpen({'enabled': 1}), isTrue);
    expect(familyRequestsOpen(const {}), isFalse);
  });

  testWidgets('the family mark comes before the blue tick, never merged',
      (t) async {
    await t.pumpWidget(const MaterialApp(
        home: Scaffold(
            body: VerifiedMarks(verified: true, family: true, size: 20))));
    expect(find.byType(FamilyBadge), findsOneWidget);
    expect(find.byIcon(Icons.verified), findsOneWidget);
    final badgeX = t.getTopLeft(find.byType(FamilyBadge)).dx;
    final tickX = t.getTopLeft(find.byIcon(Icons.verified)).dx;
    expect(badgeX, lessThan(tickX));
  });

  testWidgets('a verified person with no family flag gets the tick alone',
      (t) async {
    await t.pumpWidget(const MaterialApp(
        home: Scaffold(body: VerifiedMarks(verified: true, family: false))));
    expect(find.byType(FamilyBadge), findsNothing);
    expect(find.byIcon(Icons.verified), findsOneWidget);
  });

  testWidgets('badges_visible 0 removes the family mark but keeps the tick',
      (t) async {
    familyBadgesAllowed.value = false;
    addTearDown(() => familyBadgesAllowed.value = true);
    await t.pumpWidget(const MaterialApp(
        home: Scaffold(body: VerifiedMarks(verified: true, family: true))));
    expect(find.byType(FamilyBadge), findsNothing);
    expect(find.byIcon(Icons.verified), findsOneWidget);
  });

  testWidgets('a person with neither mark draws nothing at all', (t) async {
    await t.pumpWidget(const MaterialApp(
        home: Scaffold(body: VerifiedMarks())));
    expect(find.byType(FamilyBadge), findsNothing);
    expect(find.byIcon(Icons.verified), findsNothing);
  });
}
