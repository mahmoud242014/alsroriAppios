import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:network_image_mock/network_image_mock.dart';
import 'package:alsrori_app/screens/settings_blocking/components/blocked_user_item.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<List<String>> pumpItem(WidgetTester t, Future<bool> Function(String) api, {bool tapTwice = false}) async {
    final calls = <String>[];
    unblockApi = (id) {
      calls.add(id);
      return api(id);
    };
    final removed = <String>[];
    await mockNetworkImagesFor(() async {
      await t.pumpWidget(MaterialApp(
        home: Scaffold(
          body: BlockedUserItem(
            user: {'user_id': '42', 'user_fullname': 'X Y', 'user_picture': 'https://example.com/a.jpg', 'user_is_online': '0'},
            onUnblocked: (u) => removed.add('${u['user_id']}'),
          ),
        ),
      ));
      await t.pump();
      await t.tap(find.byType(ElevatedButton));
      await t.pump();
      if (tapTwice) await t.tap(find.byType(ElevatedButton), warnIfMissed: false);
      await t.pump(const Duration(milliseconds: 100));
    });
    return [calls.join(','), removed.join(',')];
  }

  testWidgets('verified success removes the row after exactly one request', (t) async {
    final r = await pumpItem(t, (_) async => true);
    expect(r, ['42', '42']);
  });

  testWidgets('failure keeps the row, shows an error, no automatic retry', (t) async {
    final r = await pumpItem(t, (_) async => false);
    expect(r, ['42', '']);
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('Could not complete the action'), findsOneWidget);
  });

  testWidgets('a second tap while the request is in flight sends nothing', (t) async {
    final r = await pumpItem(t, (_) => Future.delayed(const Duration(seconds: 1), () => true), tapTwice: true);
    expect(r[0], '42', reason: 'exactly one request for two taps');
    await t.pump(const Duration(seconds: 2));
  });
}
