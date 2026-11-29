import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:alsrori_app/screens/feed/reactors_sheet.dart';

/// Simulated API only: checks request shape, tabs, badges, retry and paging. No real server was called.
Map<String, dynamic> person(int id, String r) => {
      'user_id': id, 'user_name': 'u$id', 'user_firstname': 'F$id', 'user_lastname': 'L',
      'user_fullname': id.isOdd ? 'اسم $id' : 'Person $id', 'user_picture': '', 'reaction': r,
    };

void main() {
  late List<Map> calls;
  setUp(() {
    calls = [];
    debugReactorsApi = null;
  });
  tearDown(() => debugReactorsApi = null);

  Widget host({double w = 360, TextDirection dir = TextDirection.ltr, Key? rb}) => Directionality(
      textDirection: dir,
      child: MediaQuery(
          data: MediaQueryData(size: Size(w, 700)),
          child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: ThemeData.dark(),
              builder: (c, ch) => Directionality(textDirection: dir, child: ch!),
              home: Scaffold(
                  body: RepaintBoundary(
                      key: rb,
                      child: const ReactorsSheet(postId: '27', counts: {'like': 3, 'love': 1, 'haha': 1}))))));

  testWidgets('loads All, then a type tab asks the server for that type; per-person badge matches the row reaction', (t) async {
    t.view.physicalSize = const Size(360, 700);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    debugReactorsApi = (e, q) async {
      calls.add({'e': e, ...q});
      final type = q['type'];
      final rows = type == 'love' ? [person(2, 'love')] : [person(1, 'like'), person(2, 'love'), person(3, 'haha')];
      return {'statusCode': 200, 'body': {'data': rows, 'has_more': false}};
    };
    await t.pumpWidget(host());
    await t.pump();
    await t.pump();
    expect(calls.single, {'e': 'feed/post/reactors', 'id': '27', 'type': 'all', 'offset': '0'});
    expect(find.byKey(const Key('reactor_badge_1_like')), findsOneWidget);
    expect(find.byKey(const Key('reactor_badge_2_love')), findsOneWidget);
    expect(find.byKey(const Key('reactor_badge_3_haha')), findsOneWidget);
    expect(find.byKey(const Key('reactors_tab_sad')), findsNothing, reason: 'only types present on the post');
    await t.tap(find.byKey(const Key('reactors_tab_love')));
    await t.pump();
    await t.pump();
    expect(calls.last['type'], 'love');
    expect(find.byKey(const Key('reactor_1')), findsNothing);
    expect(find.byKey(const Key('reactor_2')), findsOneWidget);
    await t.tap(find.byKey(const Key('reactors_tab_all')));
    await t.pump();
    expect(calls.length, 2, reason: 'All is cached, not re-requested');
    expect(find.byKey(const Key('reactor_3')), findsOneWidget);
  });

  testWidgets('failure shows Retry (rows kept empty, no crash); retry loads', (t) async {
    t.view.physicalSize = const Size(360, 700);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    var fail = true;
    debugReactorsApi = (e, q) async {
      calls.add(q);
      if (fail) return {'statusCode': 500, 'body': {}};
      return {'statusCode': 200, 'body': {'data': [person(1, 'like')], 'has_more': false}};
    };
    await t.pumpWidget(host());
    await t.pump();
    await t.pump();
    expect(find.byKey(const Key('reactors_retry')), findsOneWidget);
    fail = false;
    await t.tap(find.byKey(const Key('reactors_retry')));
    await t.pump();
    await t.pump();
    expect(find.byKey(const Key('reactor_1')), findsOneWidget);
    expect(calls.length, 2);
  });

  testWidgets('has_more pages by offset and never repeats a page', (t) async {
    t.view.physicalSize = const Size(360, 700);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    debugReactorsApi = (e, q) async {
      calls.add(q);
      final o = int.parse(q['offset']);
      return {'statusCode': 200, 'body': {'data': [for (var i = 0; i < 20; i++) person(o * 20 + i + 1, 'like')], 'has_more': o < 1}};
    };
    await t.pumpWidget(host());
    await t.pump();
    await t.pump();
    await t.drag(find.byType(ListView).last, const Offset(0, -3000));
    await t.pump();
    await t.pump();
    await t.drag(find.byType(ListView).last, const Offset(0, -3000));
    await t.pump();
    await t.pump();
    expect(calls.map((c) => c['offset']).toList(), ['0', '1']);
  });

  for (final c in [('ltr360', 360.0, TextDirection.ltr), ('rtl320', 320.0, TextDirection.rtl)]) {
    testWidgets('render ${c.$1}', (t) async {
      t.view.physicalSize = Size(c.$2, 700);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      debugReactorsApi = (e, q) async => {
            'statusCode': 200,
            'body': {'data': [person(1, 'like'), person(2, 'love'), person(3, 'haha'), person(4, 'like')], 'has_more': false}
          };
      final k = GlobalKey();
      await t.pumpWidget(host(w: c.$2, dir: c.$3, rb: k));
      await t.pump();
      await t.pump();
      expect(tester(t), isNull);
      final bytes = await t.runAsync(() async {
        final b = k.currentContext!.findRenderObject() as RenderRepaintBoundary;
        return (await (await b.toImage(pixelRatio: 2)).toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
      });
      File('/downloads/reactors_${c.$1}.png').writeAsBytesSync(bytes!);
    });
  }
}

Object? tester(WidgetTester t) => t.takeException();
