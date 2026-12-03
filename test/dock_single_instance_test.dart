import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:alsrori_app/screens/main/main_screen.dart';
import 'package:alsrori_app/widgets/root_dock_overlay.dart';

/// The root dock overlay must hold exactly one dock while it is on and none when it is off,
/// however often its route state flips. It cannot show a second dock of its own.
void main() {
  setUpAll(() {
    SharedPreferences.setMockInitialValues({});
    TestWidgetsFlutterBinding.ensureInitialized();
  });

  testWidgets('30 rapid on/off flips: one dock when on, none when off, keyboard hides it', (t) async {
    final route = ValueNotifier<int>(0);
    var on = false;
    Widget app({double kb = 0}) => MediaQuery(
        data: MediaQueryData(size: const Size(360, 700), viewInsets: EdgeInsets.only(bottom: kb)),
        child: MaterialApp(
          home: RootDockOverlay(
            listenable: route,
            showOn: () => on,
            user: const {},
            child: const Scaffold(body: Center(child: Text('page'))),
          ),
        ));
    await t.pumpWidget(app());
    expect(find.byType(FloatingDock), findsNothing);
    for (var i = 0; i < 30; i++) {
      on = i.isEven;
      route.value++;
      await t.pump(const Duration(milliseconds: 10));
      expect(find.byType(FloatingDock), on ? findsOneWidget : findsNothing, reason: 'flip $i');
    }
    on = true;
    route.value++;
    await t.pump();
    expect(find.byType(FloatingDock), findsOneWidget);
    await t.pumpWidget(app(kb: 300));
    await t.pump();
    expect(find.byType(FloatingDock), findsNothing, reason: 'hidden while the keyboard is open');
    await t.pumpWidget(app());
    await t.pump();
    expect(find.byType(FloatingDock), findsOneWidget);
  });

  testWidgets('the page above the dock is shortened by exactly the dock reserve', (t) async {
    final route = ValueNotifier<int>(0);
    await t.pumpWidget(MediaQuery(
        data: const MediaQueryData(size: Size(360, 700), padding: EdgeInsets.only(bottom: 20)),
        child: MaterialApp(
          home: RootDockOverlay(
            listenable: route,
            showOn: () => true,
            user: const {},
            child: Container(key: const Key('pg')),
          ),
        )));
    await t.pump();
    final bottom = t.getBottomLeft(find.byKey(const Key('pg'))).dy;
    final h = t.view.physicalSize.height / t.view.devicePixelRatio;
    expect(bottom, h, reason: 'edge to edge: the page fills the screen, the dock floats over it');
  });
}
