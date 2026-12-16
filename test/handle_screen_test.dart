import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/screens/settings/handle_screen.dart';
import 'package:alsrori_app/screens/settings/handle_service.dart';
import 'package:alsrori_app/utilities/user_identity.dart';

class _Fake extends HandleService {
  _Fake(this.onRead, {this.onRequest});
  final Future<HandleResult> Function() onRead;
  final Future<HandleResult> Function(String)? onRequest;
  int reads = 0;
  int requests = 0;

  @override
  Future<HandleResult> read() {
    reads++;
    return onRead();
  }

  @override
  Future<HandleResult> request(String handle) {
    requests++;
    return onRequest?.call(handle) ?? Future.value(const HandleResult());
  }
}

Widget _wrap(Widget child) => MaterialApp(home: child);

void main() {
  testWidgets('a missing endpoint says so, and shows no field', (t) async {
    await t.pumpWidget(_wrap(HandleScreen(service: _Fake(() async => const HandleResult(missingEndpoint: true)))));
    await t.pumpAndSettle();
    expect(find.textContaining('الخدمة غير متاحة'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
  });

  testWidgets('an unverified member sees no request field', (t) async {
    await t.pumpWidget(_wrap(HandleScreen(
        service: _Fake(() async => HandleResult(state: HandleState.parse({'verified': false}))))));
    await t.pumpAndSettle();
    expect(find.textContaining('التوثيق مطلوب'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
  });

  testWidgets('a successful submit sends once and refetches', (t) async {
    final fake = _Fake(
      () async => HandleResult(state: HandleState.parse({'verified': true, 'handle_approved': false})),
      onRequest: (_) async => HandleResult(
          state: HandleState.parse({'verified': true, 'pending': {'requested': 'mahmoud_ali', 'time': '2026-12-16 23:00'}})),
    );
    await t.pumpWidget(_wrap(HandleScreen(service: fake)));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'mahmoud_ali');
    await t.pump();
    await t.tap(find.text('إرسال الطلب'));
    await t.pumpAndSettle();
    expect(fake.requests, 1);
    expect(fake.reads, 1, reason: 'the submit carried the new state, so no refetch was needed');
    expect(find.textContaining('قيد المراجعة'), findsOneWidget);
  });

  testWidgets('a second tap while the first is in flight sends nothing more', (t) async {
    final fake = _Fake(
      () async => HandleResult(state: HandleState.parse({'verified': true})),
      onRequest: (_) => Future.delayed(const Duration(milliseconds: 200), () => const HandleResult()),
    );
    await t.pumpWidget(_wrap(HandleScreen(service: fake)));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'mahmoud_ali');
    await t.pump();
    await t.tap(find.text('إرسال الطلب'));
    await t.pump(const Duration(milliseconds: 20));
    await t.tap(find.byType(FilledButton), warnIfMissed: false);
    await t.pump(const Duration(milliseconds: 400));
    await t.pumpAndSettle();
    expect(fake.requests, 1);
  });

  testWidgets('a loading read shows a spinner, not an empty form', (t) async {
    await t.pumpWidget(_wrap(HandleScreen(
        service: _Fake(() => Future.delayed(const Duration(milliseconds: 300),
            () => HandleResult(state: HandleState.parse({'verified': true})))))));
    await t.pump(const Duration(milliseconds: 50));
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await t.pump(const Duration(milliseconds: 400));
    await t.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);
  });
}
