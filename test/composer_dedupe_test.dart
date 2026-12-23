import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:network_image_mock/network_image_mock.dart';

import 'package:alsrori_app/screens/feed/post_composer_screen.dart';
import 'package:alsrori_app/utilities/upload_dedupe.dart';

/// The site keeps uploads by sha256. When the composer learns it already holds the file, it must
/// publish straight to the stored source and never run the chunked upload; when the check misses,
/// the normal upload has to happen exactly as before.
Map<String, dynamic> ok(dynamic data) => {'statusCode': 200, 'body': {'data': data}};

void main() {
  late Directory dir;
  late File video;
  late List<String> calls;
  late List<Map<String, dynamic>> publishes;
  late List<Map<String, dynamic>> checks;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('composer-dedupe');
    video = File('${dir.path}/clip.mov');
    await video.writeAsBytes(List<int>.generate(4096, (i) => i % 97));
    calls = [];
    publishes = [];
    checks = [];
  });

  tearDown(() async {
    composerVideoPicker = null;
    composerVideoUploader = null;
    composerVideoPoster = null;
    composerVideoSeconds = (f) async => null;
    fileIdentity = (f) async => FileIdentity(await sha256OfFile(f), await f.length());
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  void wire({required Map<String, dynamic> check}) {
    composerApi = (endpoint, {method, body}) async {
      calls.add(endpoint);
      switch (endpoint) {
        case 'feed/modules':
          return ok({
            'audience_choice': 0,
            'can_upload_videos': 1,
            'video_categories': [
              {'id': 3, 'name': 'News'}
            ],
          });
        case 'feed/composer/options':
          return ok({'feelings': <dynamic>[], 'feeling_values': <dynamic>[], 'can_add_location': false});
        case 'data/upload':
          return ok('videos/2026/12/fresh_upload.mov');
        case 'feed/post/publish':
          publishes.add(Map<String, dynamic>.from(body as Map));
          return ok({'processing': true});
      }
      return {'statusCode': 404, 'body': {}};
    };
    fileIdentity = (f) async => FileIdentity('a' * 64, 4096);
    uploadCheckSender = (body) async {
      checks.add(body);
      return check;
    };
    composerVideoPicker = (kind) async => XFile(video.path);
    composerVideoPoster = (f) async => null;
    /* the length of the video he picked: the site now stores it on the post */
    composerVideoSeconds = (f) async => 42;
    composerVideoUploader = (f, kind) async {
      calls.add('data/upload');
      return 'videos/2026/12/fresh_upload.mov';
    };
  }

  Future<void> publish(WidgetTester t) async {
    t.view.physicalSize = const Size(800, 1800);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(const ProviderScope(child: MaterialApp(home: PostComposerScreen())));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('pick-video')));
    /* the picked video renders a preview that animates, so settle with fixed pumps */
    for (var i = 0; i < 5; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    await t.enterText(find.byType(TextField).first, 'my clip');
    await t.pump();
    await t.tap(find.widgetWithText(FilledButton, 'Post'));
    await t.pump();
    for (var i = 0; i < 20; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    /* the publish answers processing=true, which schedules the two refresh timers */
    for (var i = 0; i < 3; i++) {
      await t.pump(const Duration(seconds: 10));
    }
  }

  testWidgets('a file the site already holds is published from its stored source, no upload', (t) async {
    await mockNetworkImagesFor(() async {
      wire(check: {
        'statusCode': 200,
        'body': {
          'status': 'success',
          'data': {
            'found': true,
            'src': 'videos/2026/12/alsrori_known.mov',
            'kind': 'video',
            'size': 4096,
            'name': 'known.mov',
            'type': 'video/quicktime',
            'thumbnail': 'photos/2026/12/known.jpg',
          },
        },
      });
      await publish(t);
      expect(checks.length, 1);
      expect(checks.single['kind'], 'video');
      expect(checks.single['size'], 4096);
      expect(calls, isNot(contains('data/upload')), reason: 'nothing is sent again');
      expect(publishes.single['video'], 'videos/2026/12/alsrori_known.mov');
      expect(publishes.single['thumbnail'], 'photos/2026/12/known.jpg');
    });
  });

  testWidgets('a miss uploads as before and publishes the new source', (t) async {
    await mockNetworkImagesFor(() async {
      wire(check: {
        'statusCode': 200,
        'body': {
          'data': {'found': false}
        },
      });
      await publish(t);
      expect(checks.length, 1);
      expect(calls, contains('data/upload'));
      expect(publishes.single['video'], 'videos/2026/12/fresh_upload.mov');
      expect(publishes.single['video_duration'], '42',
          reason: 'the publish says how long the video is, so nothing downloads it later');
    });
  });

  testWidgets('a length that cannot be read is left out, never sent as a zero', (t) async {
    await mockNetworkImagesFor(() async {
      wire(check: {
        'statusCode': 200,
        'body': {
          'data': {'found': false}
        },
      });
      composerVideoSeconds = (f) async => null;
      await publish(t);
      expect(publishes.single.containsKey('video_duration'), isFalse);
      expect(publishes.single['video'], 'videos/2026/12/fresh_upload.mov');
    });
  });
}
