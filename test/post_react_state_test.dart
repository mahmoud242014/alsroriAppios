import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:alsrori_app/screens/feed/feed_screen.dart';

Map<String, dynamic> post() => {
      'post_id': '9',
      'post_type': 'text',
      'privacy': 'public',
      'time': DateTime.now()
          .toUtc()
          .subtract(const Duration(hours: 1))
          .toString()
          .split('.')
          .first,
      'text_plain': 'hi',
      'post_author_name': 'Bob',
      'post_author_picture': '',
      'reactions_total_count': 0,
      'comments': '0',
      'shares': '0',
      'i_react': false,
    };

void main() {
  late List<String?> sent;
  setUp(() {
    sent = [];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => Directory.systemTemp.createTempSync().path,
    );
    PostCard.reactTimeout = const Duration(seconds: 20);
  });

  Future<void> pump(WidgetTester t) async {
    t.view.physicalSize = const Size(640, 1400);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(ProviderScope(
        child: MaterialApp(
            home:
                Scaffold(body: ListView(children: [PostCard(post: post())])))));
    await t.pump();
  }

  Future<void> pick(WidgetTester t, String r) async {
    final g = await t
        .startGesture(t.getCenter(find.byKey(const Key('post_react_button'))));
    await t.pump(const Duration(milliseconds: 700));
    await g.up();
    await t.pump();
    await t.tap(find.byKey(Key('reaction_item_$r')));
    await t.pump();
  }

  testWidgets('shows the choice at once while the server is still silent',
      (t) async {
    final c = Completer<int?>();
    PostCard.reactRequest = (id, r) {
      sent.add(r);
      return c.future;
    };
    await pump(t);
    await pick(t, 'angry');
    expect(find.text('Angry'), findsOneWidget);
    expect(sent, ['angry']);
    c.complete(200);
    await t.pump();
    expect(find.text('Angry'), findsOneWidget);
    await t.pumpAndSettle(const Duration(seconds: 6));
  });

  testWidgets(
      'rapid choices: one request at a time, last choice wins, no toggle back',
      (t) async {
    final cs = <Completer<int?>>[];
    PostCard.reactRequest = (id, r) {
      sent.add(r);
      final c = Completer<int?>();
      cs.add(c);
      return c.future;
    };
    await pump(t);
    await pick(t, 'love');
    await pick(t, 'wow');
    await pick(t, 'sad');
    expect(find.text('Sad'), findsOneWidget);
    expect(sent, ['love'], reason: 'second request waits for the first');
    cs[0].complete(200);
    await t.pump();
    await t.pump();
    expect(sent, ['love', 'sad'],
        reason: 'only the latest wanted state is sent');
    cs[1].complete(200);
    await t.pump();
    expect(sent.length, 2);
    expect(find.text('Sad'), findsOneWidget);
    await t.pumpAndSettle(const Duration(seconds: 6));
  });

  testWidgets(
      'definite failure: last confirmed state comes back and the user is told',
      (t) async {
    PostCard.reactRequest = (id, r) async {
      sent.add(r);
      return 403;
    };
    await pump(t);
    await pick(t, 'love');
    await t.pump();
    await t.pump();
    expect(find.text('React'), findsOneWidget);
    expect(find.text('Could not save your reaction'), findsOneWidget);
    await t.pumpAndSettle(const Duration(seconds: 6));
  });

  Future<void> pumpBox(
      WidgetTester t, ValueNotifier<Map<String, dynamic>> box) async {
    t.view.physicalSize = const Size(640, 1400);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(ProviderScope(
      child: MaterialApp(
        home: Scaffold(
            body: ValueListenableBuilder<Map<String, dynamic>>(
                valueListenable: box,
                builder: (_, p, __) =>
                    ListView(children: [PostCard(post: p)]))),
      ),
    ));
    await t.pump();
  }

  /// First request never answers until [late] completes; later ones answer 200.
  Completer<int?> lateFirst() {
    final late = Completer<int?>();
    PostCard.reactTimeout = const Duration(seconds: 2);
    PostCard.reactRequest = (id, r) {
      sent.add(r);
      return sent.length == 1 ? late.future : Future.value(200);
    };
    return late;
  }

  testWidgets(
      'no answer in time: stays as not confirmed; a newer choice waits for the late request, then is sent',
      (t) async {
    final late = lateFirst();
    await pump(t);
    await pick(t, 'haha');
    await t.pump(const Duration(seconds: 3));
    expect(find.text('Haha'), findsOneWidget);
    expect(find.text('Reaction not confirmed yet'), findsOneWidget);
    expect(sent, ['haha'], reason: 'no automatic resend');
    await t.pumpAndSettle(const Duration(seconds: 6));
    await pick(t, 'wow');
    await t.pump();
    expect(find.text('Wow'), findsOneWidget,
        reason: 'newer choice is shown at once');
    expect(sent, ['haha'], reason: 'nothing overlaps the unanswered request');
    late.complete(200);
    await t.pump();
    await t.pump();
    expect(sent, ['haha', 'wow'],
        reason: 'sent right after the late one settled');
    expect(find.text('Wow'), findsOneWidget);
    await t.pumpAndSettle(const Duration(seconds: 6));
  });

  testWidgets(
      'late request errors after a newer choice: the newer choice is still sent and kept',
      (t) async {
    final late = lateFirst();
    await pump(t);
    await pick(t, 'sad');
    await t.pump(const Duration(seconds: 3));
    await t.pumpAndSettle(const Duration(seconds: 6));
    await pick(t, 'love');
    late.complete(403);
    await t.pump();
    await t.pump();
    expect(sent, ['sad', 'love']);
    expect(find.text('Love'), findsOneWidget);
    await t.pumpAndSettle(const Duration(seconds: 6));
  });

  testWidgets(
      'late request fails and nothing newer was chosen: the last confirmed state returns',
      (t) async {
    final late = lateFirst();
    await pump(t);
    await pick(t, 'sad');
    await t.pump(const Duration(seconds: 3));
    late.complete(403);
    await t.pump();
    await t.pump();
    expect(find.text('React'), findsOneWidget);
    expect(sent, ['sad']);
    await t.pumpAndSettle(const Duration(seconds: 6));
  });

  testWidgets(
      'a feed refresh with stale data while a request is unanswered does not undo the choice',
      (t) async {
    final late = lateFirst();
    final box = ValueNotifier<Map<String, dynamic>>(post());
    await pumpBox(t, box);
    await pick(t, 'angry');
    await t.pump(const Duration(seconds: 3));
    box.value = post();
    await t.pump();
    expect(find.text('Angry'), findsOneWidget);
    late.complete(200);
    await t.pump();
    await t.pumpAndSettle(const Duration(seconds: 6));
    expect(find.text('Angry'), findsOneWidget);
    expect(sent, ['angry']);
  });

  testWidgets('leaving the screen while a request is open does not crash',
      (t) async {
    final c = Completer<int?>();
    PostCard.reactRequest = (id, r) => c.future;
    await pump(t);
    await pick(t, 'love');
    await t.pumpWidget(const MaterialApp(home: SizedBox()));
    c.complete(200);
    await t.pump();
    expect(t.takeException(), isNull);
  });
}
