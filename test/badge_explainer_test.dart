import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/widgets/family_badge.dart';

void main() {
  test('a verified account says so plainly', () {
    final said = badgeExplainer(verified: true, family: false);
    expect(said.title, 'Verified account');
    expect(said.body.toLowerCase(), contains('confirmed'));
  });

  test('a family member without the tick gets the family explanation', () {
    final said = badgeExplainer(verified: false, family: true);
    expect(said.title, 'Al-Sorori family');
    expect(said.body.toLowerCase(), contains('family'));
  });

  test('both marks together say both things', () {
    final said = badgeExplainer(verified: true, family: true);
    expect(said.title, 'Verified account');
    expect(said.body.toLowerCase(), contains('family'));
  });
}
