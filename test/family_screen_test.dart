import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:alsrori_app/screens/settings/family_screen.dart';
import 'package:alsrori_app/utilities/family_state.dart';
import 'package:alsrori_app/widgets/family_badge.dart';

class FakeClient extends FamilyClient {
  FamilyState? answer;
  FamilyWriteResult? write;
  int requests = 0;
  String? lastName;
  String? lastPath;
  String? lastMessage;

  FakeClient(this.answer, {this.write});

  @override
  Future<FamilyState?> state() async => answer;

  @override
  Future<FamilyWriteResult> request(
      {required String fullName,
      required String filePath,
      String message = ''}) async {
    requests++;
    lastName = fullName;
    lastPath = filePath;
    lastMessage = message;
    if (write != null && write!.ok) {
      answer = FamilyState.fromJson({'status': 'pending', 'enabled': 1});
    }
    return write ?? const FamilyWriteResult(true, 'Request sent');
  }
}

Future<void> pumpScreen(WidgetTester t, FakeClient client,
    {Future<String?> Function()? pick}) async {
  await t.pumpWidget(ProviderScope(
    child: MaterialApp(
        home: FamilyScreen(
            client: client,
            pickDocument: pick,
            /* the real guard reads the file from disk, which cannot happen inside a widget
               test's fake clock; the guard's own rules are covered in family_state_test */
            checkDocument: (_) async => null)),
  ));
  await t.pumpAndSettle();
}

void main() {
  testWidgets('approved shows the mark and the decision date', (t) async {
    final c = FakeClient(FamilyState.fromJson({
      'enabled': 1,
      'status': 'approved',
      'verified': 1,
      'decided_at': '2026-12-01 09:00:00',
    }));
    await pumpScreen(t, c);
    expect(find.byKey(const Key('family_approved')), findsOneWidget);
    expect(find.byType(FamilyBadge), findsOneWidget);
    expect(find.byKey(const Key('family_submit')), findsNothing);
  });

  testWidgets('pending says it is with the administrators, no form',
      (t) async {
    final c = FakeClient(FamilyState.fromJson({
      'enabled': 1,
      'status': 'pending',
      'requested_at': '2026-12-01 09:00:00',
    }));
    await pumpScreen(t, c);
    expect(find.byKey(const Key('family_pending')), findsOneWidget);
    expect(find.byKey(const Key('family_submit')), findsNothing);
  });

  testWidgets('a refusal shows the site sentence word for word', (t) async {
    final c = FakeClient(FamilyState.fromJson({
      'enabled': 1,
      'status': 'rejected',
      'reason': 'الصورة غير واضحة، أعد التصوير',
      'can_request': 0,
      'next_request_at': '2026-12-20 00:00:00',
    }));
    await pumpScreen(t, c);
    expect(find.byKey(const Key('family_refused')), findsOneWidget);
    expect(find.text('الصورة غير واضحة، أعد التصوير'), findsOneWidget);
    expect(find.byKey(const Key('family_next_request')), findsOneWidget);
    expect(find.byKey(const Key('family_submit')), findsNothing);
  });

  testWidgets('a refused person who may ask again gets the form', (t) async {
    final c = FakeClient(FamilyState.fromJson(
        {'enabled': 1, 'status': 'rejected', 'can_request': 1}));
    await pumpScreen(t, c);
    expect(find.byKey(const Key('family_submit')), findsOneWidget);
  });

  testWidgets('the form sends the name, the file and the message', (t) async {
    /* sync file work only: real async I/O never completes inside a widget test's fake clock */
    final dir = Directory.systemTemp.createTempSync('family_screen');
    final id = File('${dir.path}/id.png')..writeAsBytesSync([1, 2, 3]);
    final c = FakeClient(
        FamilyState.fromJson({'enabled': 1, 'status': 'none'}),
        write: const FamilyWriteResult(true, 'Request sent'));
    await pumpScreen(t, c, pick: () async => id.path);
    await t.enterText(find.byKey(const Key('family_name')), 'محمد السروري');
    await t.enterText(find.byKey(const Key('family_message')), 'شكراً');
    await t.tap(find.byKey(const Key('family_pick')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('family_submit')));
    await t.pumpAndSettle();
    expect(c.requests, 1);
    expect(c.lastName, 'محمد السروري');
    expect(c.lastPath, id.path);
    expect(c.lastMessage, 'شكراً');
    dir.deleteSync(recursive: true);
  });

  testWidgets('the form refuses to submit with no name or no file',
      (t) async {
    final c = FakeClient(FamilyState.fromJson({'enabled': 1, 'status': 'none'}));
    await pumpScreen(t, c);
    await t.tap(find.byKey(const Key('family_submit')));
    await t.pumpAndSettle();
    expect(c.requests, 0);
  });
}
