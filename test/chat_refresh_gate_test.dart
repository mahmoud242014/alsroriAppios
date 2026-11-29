import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:alsrori_app/screens/conversation/refresh_gate.dart';

void main() {
  test('no overlap: a request while one is running is skipped', () async {
    var now = DateTime(2026);
    final c = Completer<void>();
    var calls = 0;
    final g = ChatRefreshGate(action: () { calls++; return c.future; }, clock: () => now);
    final first = g.request();
    expect(g.busy, true);
    now = now.add(const Duration(seconds: 10));
    expect(await g.request(), false);
    expect(calls, 1);
    c.complete();
    expect(await first, true);
    expect(g.busy, false);
  });

  test('resume burst is debounced, later request runs', () async {
    var now = DateTime(2026);
    var calls = 0;
    final g = ChatRefreshGate(action: () async { calls++; }, clock: () => now);
    expect(await g.request(), true);
    for (var i = 0; i < 5; i++) {
      now = now.add(const Duration(milliseconds: 500));
      expect(await g.request(), false);
    }
    expect(calls, 1);
    now = now.add(const Duration(seconds: 3));
    expect(await g.request(), true);
    expect(calls, 2);
  });

  test('error/offline does not wedge the gate and does not throw', () async {
    var now = DateTime(2026);
    var calls = 0;
    final g = ChatRefreshGate(action: () async { calls++; throw Exception('offline'); }, clock: () => now);
    expect(await g.request(), true);
    expect(g.busy, false);
    now = now.add(const Duration(seconds: 4));
    expect(await g.request(), true);
    expect(calls, 2);
  });

  test('after dispose nothing runs', () async {
    var calls = 0;
    final g = ChatRefreshGate(action: () async { calls++; });
    g.dispose();
    expect(await g.request(), false);
    expect(calls, 0);
  });
}
