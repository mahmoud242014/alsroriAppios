import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:network_image_mock/network_image_mock.dart';

import 'package:alsrori_app/screens/feed/feed_screen.dart';

/// Reels are tall. Sharing the wide 16:9 frame with ordinary videos made every reel on the
/// feed look like a landscape clip.
Map<String, dynamic> _post(String type, String id) => {
      'post_id': id,
      'post_type': type,
      'privacy': 'public',
      'time': '2026-12-08T10:00:00',
      'text_plain': 'reel',
      'post_author_name': 'Mahmoud Ali',
      'post_author_picture': 'https://example.com/avatar.jpg',
      'reactions_total_count': 1,
      'comments': '0',
      'shares': '0',
      /* the site puts a reel's or a video's media under its own key, not in photos */
      /* no playable source in a widget test: the frame is what this checks, and the poster
         branch draws it without a video plugin */
      type: {
        'thumbnail': 'https://example.com/t1.jpg',
      },
    };

void main() {
  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => Directory.systemTemp.createTempSync().path,
    );
  });

  Future<double> frame(WidgetTester t, Map<String, dynamic> post) async {
    await mockNetworkImagesFor(() async {
      await t.pumpWidget(MaterialApp(
          home: Scaffold(
              body: ListView(children: [PostCard(post: post)]))));
      await t.pump();
      await t.pump(const Duration(milliseconds: 200));
    });
    final box = t.widget<AspectRatio>(
        find.byKey(ValueKey('post-video-${post['post_id']}')));
    return box.aspectRatio;
  }

  testWidgets('a reel is drawn tall, a video keeps its wide frame', (t) async {
    t.view.physicalSize = const Size(900, 2400);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);
    expect(await frame(t, _post('reel', '31')), closeTo(9 / 16, 0.0001));
    expect(await frame(t, _post('video', '32')), closeTo(16 / 9, 0.0001));
  });
}
