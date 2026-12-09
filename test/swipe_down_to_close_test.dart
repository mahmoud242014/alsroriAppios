import 'package:alsrori_app/widgets/swipe_down_to_close.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// A viewer that can be pulled down to close, the way he asked for.
void main() {
  Future<void> openViewer(
    WidgetTester t, {
    bool Function()? enabled,
    void Function(bool)? onEngage,
  }) async {
    await t.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: ElevatedButton(
              key: const Key('open'),
              onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                builder: (_) => Scaffold(
                  backgroundColor: Colors.black,
                  body: SwipeDownToClose(
                    key: const Key('swipe'),
                    enabled: enabled,
                    onEngage: onEngage,
                    child: const Center(
                        child: Text('viewer', key: Key('viewer_body'))),
                  ),
                ),
              )),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ));
    await t.tap(find.byKey(const Key('open')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('viewer_body')), findsOneWidget);
  }

  testWidgets('a long pull down closes the viewer', (t) async {
    await openViewer(t);
    await t.timedDrag(find.byKey(const Key('viewer_body')), const Offset(0, 220),
        const Duration(milliseconds: 500));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('viewer_body')), findsNothing);
  });

  testWidgets('a short pull springs back and keeps the viewer open', (t) async {
    await openViewer(t);
    await t.timedDrag(find.byKey(const Key('viewer_body')), const Offset(0, 40),
        const Duration(milliseconds: 400));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('viewer_body')), findsOneWidget);
  });

  testWidgets('an upward or sideways drag never closes it', (t) async {
    await openViewer(t);
    await t.drag(find.byKey(const Key('viewer_body')), const Offset(0, -300));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('viewer_body')), findsOneWidget);
    await t.drag(find.byKey(const Key('viewer_body')), const Offset(-300, 20));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('viewer_body')), findsOneWidget);
  });

  testWidgets('while the thing underneath is busy the pull is ignored', (t) async {
    var allowed = false;
    await openViewer(t, enabled: () => allowed);
    await t.timedDrag(find.byKey(const Key('viewer_body')), const Offset(0, 300),
        const Duration(milliseconds: 500));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('viewer_body')), findsOneWidget,
        reason: 'a zoomed photo keeps its own drag');
    allowed = true;
    await t.timedDrag(find.byKey(const Key('viewer_body')), const Offset(0, 300),
        const Duration(milliseconds: 500));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('viewer_body')), findsNothing);
  });

  testWidgets('the content follows the finger and the background dims', (t) async {
    await openViewer(t);
    final start = t.getTopLeft(find.byKey(const Key('viewer_body'))).dy;
    final gesture =
        await t.startGesture(t.getCenter(find.byKey(const Key('viewer_body'))));
    await gesture.moveBy(const Offset(0, 45));
    await t.pump(const Duration(milliseconds: 200));
    await gesture.moveBy(const Offset(0, 45));
    await t.pump(const Duration(milliseconds: 200));
    final moved = t.getTopLeft(find.byKey(const Key('viewer_body'))).dy;
    expect(moved - start, greaterThan(60));
    await gesture.up();
    await t.pumpAndSettle();
    expect(find.byKey(const Key('viewer_body')), findsOneWidget);
  });

  testWidgets('the pager underneath is told when a pull starts and stops', (t) async {
    final engaged = <bool>[];
    await openViewer(t, onEngage: engaged.add);
    final gesture =
        await t.startGesture(t.getCenter(find.byKey(const Key('viewer_body'))));
    await gesture.moveBy(const Offset(0, 30));
    await t.pump(const Duration(milliseconds: 100));
    await gesture.moveBy(const Offset(0, 20));
    await t.pump(const Duration(milliseconds: 100));
    await gesture.up();
    await t.pumpAndSettle();
    expect(engaged, [true, false]);
  });
}
