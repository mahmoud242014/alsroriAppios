import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:network_image_mock/network_image_mock.dart';

import 'package:alsrori_app/screens/feed/feed_screen.dart';

/// Speed guard for the home feed: how much work a scroll costs.
///
/// The feed is a ListView.builder, so a card should build when it mounts and then only when its own
/// state changes - not on every scroll frame and not when a sibling scrolls into view.
Map<String, dynamic> post(String id) => {
      'post_id': id,
      'post_type': 'text',
      'privacy': 'public',
      'time': DateTime.now().toUtc().subtract(const Duration(hours: 3)).toString().split('.').first,
      'text_plain': 'post $id',
      'post_author_name': 'Mahmoud Ali',
      'post_author_picture': 'https://example.com/avatar.jpg',
      'reactions_total_count': 0,
      'comments': '0',
      'shares': '0',
    };

void main() {
  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => Directory.systemTemp.createTempSync().path,
    );
  });

  testWidgets('scrolling the feed builds each card a bounded number of times', (t) async {
    final builds = <String, int>{};
    var mountedFirst = <String, int>{};
    t.view.physicalSize = const Size(800, 1400);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await mockNetworkImagesFor(() async {
      await t.pumpWidget(MaterialApp(
        home: Scaffold(
          body: ListView.builder(
            controller: controller,
            itemCount: 30,
            itemBuilder: (context, i) {
              final p = post('$i');
              return Builder(builder: (_) {
                builds[p['post_id']] = (builds[p['post_id']] ?? 0) + 1;
                return PostCard(post: p);
              });
            },
          ),
        ),
      ));
      await t.pump();
      mountedFirst = Map<String, int>.from(builds);
      for (var i = 0; i < 3; i++) {
        controller.jumpTo(controller.offset + 1200);
        await t.pump();
      }
      await t.pump(const Duration(milliseconds: 100));
    });
    final worst = builds.entries.reduce((a, b) => a.value >= b.value ? a : b);
    // ignore: avoid_print
    print('FEEDBUILDS first_screen=${mountedFirst.length} cards=${builds.length} worst=${worst.key}:${worst.value} '
        'total=${builds.values.fold<int>(0, (a, b) => a + b)}');
    expect(worst.value, lessThanOrEqualTo(3),
        reason: 'a card that builds more than three times over three scroll jumps is redoing work it should not');
  });
}
