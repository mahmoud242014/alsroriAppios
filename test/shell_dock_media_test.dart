import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:alsrori_app/screens/main/main_screen.dart';
import 'package:alsrori_app/widgets/photo_grid.dart';
import 'package:alsrori_app/widgets/tab_navigator.dart';

class _P extends RouteInformationParser<int> {
  @override
  Future<int> parseRouteInformation(RouteInformation r) async => 0;
}

class _D extends RouterDelegate<int> with ChangeNotifier {
  final Widget w;
  _D(this.w);
  @override
  Widget build(BuildContext context) => w;
  @override
  Future<void> setNewRoutePath(int c) async {}
  @override
  Future<bool> popRoute() async => false;
}

void main() {
  testWidgets('home tab: dock hidden over the real photo gallery opened from a post, back restores it; profile-like screens and the dock Reels section keep it', (t) async {
    TestWidgetsFlutterBinding.ensureInitialized();
    t.view.physicalSize = const Size(540, 1080);
    t.view.devicePixelRatio = 1.5;
    addTearDown(t.view.reset);
    final rec = ui.PictureRecorder();
    final c = Canvas(rec);
    c.drawRect(const Rect.fromLTWH(0, 0, 40, 60), Paint()..color = const Color(0xFF3A7BD5));
    c.drawRect(const Rect.fromLTWH(0, 30, 40, 30), Paint()..color = const Color(0xFFE67E22));
    final png = (await t.runAsync(() async => (await (await rec.endRecording().toImage(40, 60)).toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List()))!;
    final shot = GlobalKey();
    await t.pumpWidget(MaterialApp.router(
      routeInformationParser: _P(),
      routerDelegate: _D(RepaintBoundary(
        key: shot,
        child: Scaffold(
          extendBody: true,
          body: TabNavigator(
            navigatorKey: homeNavigatorKey,
            root: (c) => Scaffold(
              body: ListView(children: [
                SizedBox(
                  height: 300,
                  child: PostPhotosGrid(
                      photos: const [{'source': 'a'}, {'source': 'b'}],
                      photoBuilder: (u) => Container(color: Colors.indigo),
                      galleryProvider: (_) => MemoryImage(png)),
                ),
                TextButton(
                    key: const Key('profile'),
                    onPressed: () => Navigator.of(c).push(MaterialPageRoute(builder: (_) => const Scaffold(body: Text('profile')))),
                    child: const Text('profile')),
              ]),
            ),
          ),
          bottomNavigationBar: ShellDockGate(
              activeIndex: 0,
              child: FloatingDock(
                  activeIndex: 0,
                  avatarUrl: null,
                  onSelect: dockSelect,
                  messagesCounter: '0',
                  notificationsCounter: '0')),
        ),
      )),
    ));
    Future<void> settle() async {
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 300));
      }
    }

    await settle();
    expect(find.byType(FloatingDock), findsOneWidget, reason: 'bar on the feed');
    await t.tap(find.byKey(const Key('photo_tile_0')));
    await settle();
    expect(find.byType(FloatingDock), findsNothing, reason: 'no bar over the photo viewer');
    await t.runAsync(() async {
      final b = shot.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final d = await (await b.toImage(pixelRatio: 1)).toByteData(format: ui.ImageByteFormat.png);
      File('/downloads/home_photo_nodock.png').writeAsBytesSync(d!.buffer.asUint8List());
    });
    homeNavigatorKey.currentState!.pop();
    await settle();
    expect(find.byType(FloatingDock), findsOneWidget, reason: 'back restores the bar');
    await t.tap(find.byKey(const Key('profile')));
    await settle();
    expect(find.text('profile'), findsOneWidget);
    expect(find.byType(FloatingDock), findsOneWidget, reason: 'ordinary screens keep the bar');
    homeNavigatorKey.currentState!.pop();
    await settle();
    openHomeSection('reels', (_) => const Scaffold(body: Text('reels section')));
    await settle();
    expect(find.text('reels section'), findsOneWidget);
    expect(find.byType(FloatingDock), findsOneWidget, reason: 'dock-selected section keeps the bar');
    await t.pump(const Duration(seconds: 12));
  });
}
