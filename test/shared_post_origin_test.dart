import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:alsrori_app/screens/feed/feed_screen.dart';
import 'package:alsrori_app/screens/feed/post_detail_screen.dart';

Map<String, dynamic> originPost() => {
      'post_id': '42',
      'post_type': 'text',
      'privacy': 'public',
      'time': DateTime.now()
          .toUtc()
          .subtract(const Duration(hours: 2))
          .toString()
          .split('.')
          .first,
      'text_plain': 'the original words',
      'post_author_name': 'Original Author',
      'post_author_picture': '',
      'reactions_total_count': 3,
      'comments': '1',
      'shares': '0',
    };

Map<String, dynamic> sharedPost({bool withOrigin = true}) => {
      'post_id': '9',
      'post_type': 'shared',
      'privacy': 'public',
      'time': DateTime.now()
          .toUtc()
          .subtract(const Duration(hours: 1))
          .toString()
          .split('.')
          .first,
      'text_plain': 'worth a look',
      'post_author_name': 'Sharer',
      'post_author_picture': '',
      'reactions_total_count': 0,
      'comments': '0',
      'shares': '0',
      'i_react': false,
      if (withOrigin) 'origin': originPost(),
    };

void main() {
  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => Directory.systemTemp.createTempSync().path,
    );
  });

  Future<void> pump(WidgetTester t, Map<String, dynamic> p) async {
    t.view.physicalSize = const Size(640, 1400);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(ProviderScope(
        child: MaterialApp(
            home: Scaffold(body: ListView(children: [PostCard(post: p)])))));
    await t.pump();
  }

  testWidgets(
      'a shared post shows the share line and the original post inside it',
      (t) async {
    await pump(t, sharedPost());
    expect(find.text('worth a look'), findsOneWidget);
    expect(find.text('Original Author'), findsOneWidget);
    expect(find.text('the original words'), findsOneWidget);
    expect(find.byKey(const Key('shared_origin_tap')), findsOneWidget);
  });

  testWidgets('a shared post without an origin shows a quiet unavailable notice',
      (t) async {
    await pump(t, sharedPost(withOrigin: false));
    expect(find.byKey(const Key('shared_origin_missing')), findsOneWidget);
    expect(find.text('This post is not available'), findsOneWidget);
  });

  testWidgets('tapping the original opens the original post', (t) async {
    final loaded = <String>[];
    debugPostLoader = (id) async {
      loaded.add(id);
      return originPost();
    };
    addTearDown(() => debugPostLoader = null);
    await pump(t, sharedPost());
    await t.tap(find.byKey(const Key('shared_origin_tap')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    expect(find.byType(PostDetailScreen), findsOneWidget);
    expect(loaded, ['42']);
    expect(find.text('the original words'), findsWidgets);
  });
}
