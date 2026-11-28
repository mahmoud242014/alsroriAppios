import 'dart:convert';
import 'package:alsrori_app/screens/feed/product_write_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Run with --dart-define=FX_COVER=files/2026/11/x.jpg (the test cover hook).
Future<bool?> _run(WidgetTester t, http.Client client, List<String> calls, {Map<String, String> extra = const {}}) async {
  SharedPreferences.setMockInitialValues({});
  await t.binding.setSurfaceSize(const Size(400, 1000));
  bool? result;
  var done = false;
  await http.runWithClient(() async {
    await t.pumpWidget(MaterialApp(
      home: Builder(
        builder: (c) => TextButton(
          onPressed: () async {
            result = await Navigator.of(c).push<bool>(MaterialPageRoute(builder: (_) => const ProductWriteScreen(categories: [{'id': 3, 'name': 'Phones'}])));
            done = true;
          },
          child: const Text('open'),
        ),
      ),
    ));
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    expect(find.textContaining('Physical products only'), findsOneWidget);
    await t.enterText(find.byType(TextField).at(0), 'Used phone');
    await t.enterText(find.byType(TextField).at(1), '1500');
    await t.enterText(find.byType(TextField).at(2), '1');
    await t.tap(find.text('Category'));
    await t.pumpAndSettle();
    await t.tap(find.text('Phones').last);
    await t.pumpAndSettle();
    await t.tap(find.text('Condition'));
    await t.pumpAndSettle();
    await t.tap(find.text('Used').last);
    await t.pumpAndSettle();
    await t.ensureVisible(find.byKey(const ValueKey('pw-photo')));
    await t.tap(find.byKey(const ValueKey('pw-photo')));
    await t.pumpAndSettle();
    await t.ensureVisible(find.byKey(const ValueKey('pw-submit')));
    await t.tap(find.byKey(const ValueKey('pw-submit')));
    await t.pumpAndSettle(const Duration(milliseconds: 100), EnginePhase.sendSemanticsUpdate, const Duration(seconds: 5));
  }, () => client);
  return done ? result : null;
}

void main() {
  testWidgets('success posts one physical listing body and pops with true', (t) async {
    final calls = <String>[];
    final client = MockClient((r) async {
      calls.add('${r.method} ${r.url.path} ${r.body}');
      return http.Response(jsonEncode({'status': 'success', 'data': {'post_id': 9}}), 200);
    });
    final r = await _run(t, client, calls);
    final posts = calls.where((c) => c.contains('feed/product/publish')).toList();
    expect(posts.length, 1);
    final body = jsonDecode(posts.first.substring(posts.first.indexOf('{'))) as Map;
    expect(body['name'], 'Used phone');
    expect(body['status'], 'old');
    expect(body['category'], '3');
    expect(body.containsKey('is_digital'), isFalse);
    expect(body.containsKey('product_url'), isFalse);
    expect(body['photos'], hasLength(1));
    expect(find.byType(ProductWriteScreen), findsNothing);
    expect(r, isTrue);
  });
  testWidgets('server error keeps the form and shows the message', (t) async {
    final calls = <String>[];
    final client = MockClient((r) async => http.Response(jsonEncode({'status': 'error', 'message': 'You have reached the maximum products limit'}), 400));
    await _run(t, client, calls);
    expect(find.byType(ProductWriteScreen), findsOneWidget);
    expect(find.text('You have reached the maximum products limit'), findsOneWidget);
  });
  testWidgets('missing fields never reach the network', (t) async {
    final calls = <String>[];
    SharedPreferences.setMockInitialValues({});
    await t.binding.setSurfaceSize(const Size(400, 1000));
    await http.runWithClient(() async {
      await t.pumpWidget(const MaterialApp(home: ProductWriteScreen(categories: [{'id': 3, 'name': 'Phones'}])));
      await t.ensureVisible(find.byKey(const ValueKey('pw-submit')));
      await t.tap(find.byKey(const ValueKey('pw-submit')));
      await t.pumpAndSettle();
    }, () => MockClient((r) async {
      calls.add(r.url.path);
      return http.Response('{}', 200);
    }));
    expect(calls, isEmpty);
    expect(find.textContaining('Fill in the name'), findsOneWidget);
  });
}
