import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:alsrori_app/utilities/family_state.dart';

void main() {
  test('a full state reads every field the site sends', () {
    final s = FamilyState.fromJson({
      'enabled': 1,
      'status': 'rejected',
      'verified': 0,
      'reason': 'الصورة غير واضحة',
      'requested_at': '2026-12-01 10:00:00',
      'decided_at': '2026-12-02 11:30:00',
      'can_request': 1,
      'next_request_at': '2026-12-20 00:00:00',
      'timezone': 'UTC',
      'signup_prompt_due': 1,
    });
    expect(s.enabled, isTrue);
    expect(s.status, FamilyStatus.rejected);
    expect(s.reason, 'الصورة غير واضحة');
    expect(s.canRequest, isTrue);
    expect(s.signupPromptDue, isTrue);
    expect(s.requestedAt, isNotNull);
    expect(s.nextRequestAt, isNotNull);
    /* the site sends UTC with no zone marker; the screen shows local time */
    expect(s.nextRequestAt!.isUtc, isFalse);
  });

  test('missing keys are neutral, never a throw and never a wrong state', () {
    final s = FamilyState.fromJson(const {});
    expect(s.status, FamilyStatus.none);
    expect(s.enabled, isFalse);
    expect(s.verified, isFalse);
    expect(s.reason, isEmpty);
    expect(s.requestedAt, isNull);
    expect(s.canOpenForm, isTrue);
  });

  test('an unknown status falls back to none rather than inventing a screen',
      () {
    expect(FamilyState.fromJson({'status': 'something'}).status,
        FamilyStatus.none);
    expect(FamilyState.fromJson({'status': 'APPROVED'}).status,
        FamilyStatus.approved);
  });

  test('the form opens only where the site allows a request', () {
    expect(
        FamilyState.fromJson({'status': 'pending'}).canOpenForm, isFalse);
    expect(FamilyState.fromJson({'status': 'approved'}).canOpenForm, isFalse);
    expect(FamilyState.fromJson({'status': 'rejected', 'can_request': 0})
        .canOpenForm, isFalse);
    expect(FamilyState.fromJson({'status': 'rejected', 'can_request': 1})
        .canOpenForm, isTrue);
    expect(FamilyState.fromJson({'status': 'revoked', 'can_request': 1})
        .canOpenForm, isTrue);
  });

  test('the ID guard refuses a wrong type and a file over 8 MB', () async {
    final dir = await Directory.systemTemp.createTemp('family');
    final ok = File('${dir.path}/id.png')..writeAsBytesSync([1, 2, 3]);
    final bad = File('${dir.path}/id.txt')..writeAsBytesSync([1]);
    final big = File('${dir.path}/big.png')
      ..writeAsBytesSync(List.filled(kFamilyIdMaxBytes + 1, 0));
    expect(await familyIdProblem(ok.path), isNull);
    expect(await familyIdProblem(bad.path), isNotNull);
    expect(await familyIdProblem(big.path), isNotNull);
    expect(await familyIdProblem('${dir.path}/missing.png'), isNotNull);
    await dir.delete(recursive: true);
  });
}
