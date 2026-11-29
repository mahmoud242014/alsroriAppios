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
  late int reads;
  setUp(() {
    sent = [];
    reads = 0;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => Directory.systemTemp.createTempSync().path,
    );
    PostCard.reactTimeout = const Duration(seconds: 20);
  });
  Future<void> pump(WidgetTester t) async {
    t.view.physicalSize = const Size(640, 1400);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(ProviderScope(child: MaterialApp(home: Scaffold(body: ListView(children: [PostCard(post: post())])))));
    await t.pump();
  }

  Future<void> pick(WidgetTester t, String r) async {
    final g = await t.startGesture(t.getCenter(find.byKey(const Key('post_react_button'))));
    await t.pump(const Duration(milliseconds: 700));
    await g.up();
    await t.pump();
    await t.tap(find.byKey(Key('reaction_item_$r')));
    await t.pump();
  }

  Map<String, dynamic> truth(String? r) => {'post_id': '9', 'i_react': r != null, 'i_reaction': r, 'reactions_total_count': r != null ? 1 : 0};

  for (final c in <String, Future<int?> Function()>{
    '500': () async => 500,
    'malformed answer (0)': () async => 0,
    'exception': () async => throw Exception('net'),
    'null': () async => null,
  }.entries) {
    testWidgets('${c.key}: unknown, choice stays on screen, post re-read, saved confirmed, never resent', (t) async {
      PostCard.reactRequest = (id, r) {
        sent.add(r);
        return c.value();
      };
      PostCard.readRequest = (id) async {
        reads++;
        return truth('love');
      };
      await pump(t);
      await pick(t, 'love');
      await t.pump();
      await t.pump();
      expect(reads, 1);
      expect(find.text('Love'), findsOneWidget);
      expect(find.text('Reaction saved'), findsOneWidget);
      expect(find.text('Could not save your reaction'), findsNothing);
      expect(sent, ['love']);
      await t.pumpAndSettle(const Duration(seconds: 6));
      expect(sent, ['love'], reason: 'never resent by itself');
    });
  }

  testWidgets('re-read shows it was NOT stored: server state returns and the user is told', (t) async {
    PostCard.reactRequest = (id, r) async {
      sent.add(r);
      return 500;
    };
    PostCard.readRequest = (id) async => truth(null);
    await pump(t);
    await pick(t, 'love');
    await t.pump();
    await t.pump();
    expect(find.text('React'), findsOneWidget);
    expect(find.text('Your reaction is not currently shown on the post. It may still be saved.'), findsOneWidget);
    expect(find.byType(SnackBarAction), findsNothing, reason: 'after unknown plus mismatch there is no action that resends the uncertain write');
    expect(sent, ['love']);
    await t.pumpAndSettle(const Duration(seconds: 6));
  });

  testWidgets('re-read fails: the state stays explicitly unconfirmed (never shown as saved), no resend, Check again only re-reads', (t) async {
    PostCard.reactRequest = (id, r) async {
      sent.add(r);
      return sent.length == 1 ? 500 : 200;
    };
    var fail = true;
    PostCard.readRequest = (id) async {
      reads++;
      if (fail) throw Exception('down');
      return truth('love');
    };
    await pump(t);
    await pick(t, 'love');
    await t.pump();
    await t.pump();
    expect(find.text('Reaction not confirmed. Could not check the post.'), findsOneWidget);
    expect(find.text('Reaction saved'), findsNothing);
    expect(sent, ['love']);
    /* a newer tap while unconfirmed is shown but not sent yet */
    await pick(t, 'sad');
    await t.pump(const Duration(milliseconds: 900));
    expect(sent, ['love']);
    expect(find.text('Reaction not confirmed yet'), findsOneWidget);
    fail = false;
    await t.pump(const Duration(seconds: 1));
    await t.tap(find.text('Check again'));
    await t.pump();
    await t.pump();
    expect(reads, 2);
    expect(sent, ['love', 'sad'], reason: 'the newer deliberate choice is sent once the state is known');
    await t.pumpAndSettle(const Duration(seconds: 6));
  });

  testWidgets('a known rejection (403) is not unknown: reverts with Retry and no re-read', (t) async {
    PostCard.reactRequest = (id, r) async {
      sent.add(r);
      return 403;
    };
    PostCard.readRequest = (id) async {
      reads++;
      return truth(null);
    };
    await pump(t);
    await pick(t, 'love');
    await t.pump();
    await t.pump();
    expect(find.text('React'), findsOneWidget);
    expect(find.text('Could not save your reaction'), findsOneWidget);
    expect(reads, 0);
    await t.pumpAndSettle(const Duration(seconds: 6));
  });

  testWidgets('a newer choice made while the re-read is pending is not overwritten by the old read', (t) async {
    PostCard.reactRequest = (id, r) async {
      sent.add(r);
      return sent.length == 1 ? 500 : 200;
    };
    final read = Completer<Map<String, dynamic>?>();
    PostCard.readRequest = (id) {
      reads++;
      return read.future;
    };
    await pump(t);
    await pick(t, 'love');
    await t.pump();
    await pick(t, 'wow');
    expect(find.text('Wow'), findsOneWidget);
    read.complete(truth('love'));
    await t.pump();
    await t.pump();
    await t.pump();
    expect(find.text('Wow'), findsOneWidget, reason: 'old read must not overwrite the newer choice');
    expect(sent, ['love', 'wow']);
    await t.pumpAndSettle(const Duration(seconds: 6));
  });

  testWidgets('leaving the screen while the re-read is pending does not crash', (t) async {
    PostCard.reactRequest = (id, r) async => 500;
    final read = Completer<Map<String, dynamic>?>();
    PostCard.readRequest = (id) => read.future;
    await pump(t);
    await pick(t, 'love');
    await t.pump();
    await t.pumpWidget(const SizedBox());
    read.complete(truth('love'));
    await t.pump();
    await t.pumpAndSettle(const Duration(seconds: 6));
  });
}
