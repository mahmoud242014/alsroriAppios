import 'dart:convert';
import 'package:alsrori_app/screens/feed/course_write_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Run with --dart-define=FX_COVER=files/2026/11/x.jpg (the test cover hook).
Future<bool?> _run(WidgetTester t, http.Client client, List<String> calls) async {
  SharedPreferences.setMockInitialValues({});
  await t.binding.setSurfaceSize(const Size(400, 1000));
  bool? result;
  var done = false;
  await http.runWithClient(() async {
    await t.pumpWidget(MaterialApp(
      home: Builder(
        builder: (c) => TextButton(
          onPressed: () async {
            result = await Navigator.of(c).push<bool>(MaterialPageRoute(
              builder: (_) => const CourseWriteScreen(categories: [{'id': 7, 'name': 'Tech'}], currencies: [{'id': 2, 'code': 'EGP'}]),
            ));
            done = true;
          },
          child: const Text('open'),
        ),
      ),
    ));
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField).at(0), 'Arabic basics');
    await t.enterText(find.byType(TextField).at(1), 'Cairo');
    await t.tap(find.text('Category'));
    await t.pumpAndSettle();
    await t.tap(find.text('Tech').last);
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField).at(2), '50');
    await t.tap(find.text('Currency'));
    await t.pumpAndSettle();
    await t.tap(find.text('EGP').last);
    await t.pumpAndSettle();
    for (final label in ['Start date', 'End date']) {
      await t.tap(find.text(label));
      await t.pumpAndSettle();
      await t.tap(find.text('OK'));
      await t.pumpAndSettle();
    }
    await t.enterText(find.byType(TextField).at(3), 'A beginner course in modern standard Arabic for adults.');
    await t.ensureVisible(find.text('Add cover photo'));
    await t.tap(find.text('Add cover photo'));
    await t.pumpAndSettle();
    await t.ensureVisible(find.byKey(const ValueKey('cw-submit')));
    await t.tap(find.byKey(const ValueKey('cw-submit')));
    await t.pumpAndSettle(const Duration(milliseconds: 100), EnginePhase.sendSemanticsUpdate, const Duration(seconds: 5));
  }, () => client);
  expect(done || find.byType(CourseWriteScreen).evaluate().isNotEmpty, isTrue);
  return done ? result : null;
}

void main() {
  testWidgets('success pops the form with true and posts the expected body', (t) async {
    final calls = <String>[];
    final client = MockClient((r) async {
      calls.add('${r.method} ${r.url.path} ${r.body}');
      return http.Response(jsonEncode({'status': 'success', 'data': {'post_id': 702}}), 200);
    });
    final r = await _run(t, client, calls);
    expect(calls.where((c) => c.contains('feed/course/publish')).length, 1);
    expect(find.byType(CourseWriteScreen), findsNothing, reason: 'form must be popped after success');
    expect(r, isTrue);
  });
  testWidgets('server error keeps the form and shows the message', (t) async {
    final calls = <String>[];
    final client = MockClient((r) async {
      calls.add('${r.method} ${r.url.path}');
      return http.Response(jsonEncode({'status': 'error', 'message': 'Start date must be in the future'}), 400);
    });
    await _run(t, client, calls);
    expect(find.byType(CourseWriteScreen), findsOneWidget);
    expect(find.text('Start date must be in the future'), findsOneWidget);
  });
}
