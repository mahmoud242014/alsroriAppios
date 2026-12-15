import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/screens/feed/feed_screen.dart';

import 'support/app_fonts.dart';

/// Writes the real post card with a like on it, so the count badge in the stats row and the button in
/// the action bar can be looked at together instead of assumed to match.
void main() {
  setUpAll(loadAppFonts);

  setUp(() {
    /* the avatar goes through the image cache, which asks for a temporary directory */
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => Directory.systemTemp.createTempSync().path,
    );
  });

  testWidgets('render a liked post card', (t) async {
    t.view.physicalSize = const Size(1170, 1500);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    const key = ValueKey('shot');

    final post = <String, dynamic>{
      'post_id': '9',
      'post_type': 'text',
      'privacy': 'public',
      'time': DateTime.now()
          .toUtc()
          .subtract(const Duration(hours: 1))
          .toString()
          .split('.')
          .first,
      'text_plain': 'منشور للتجربة',
      'post_author_name': 'محمود',
      'post_author_picture': '',
      'reactions_total_count': 1,
      'reactions': {'like': '1'},
      'i_react': true,
      'i_reaction': 'like',
      'comments': '0',
      'shares': '0',
    };

    await t.pumpWidget(ProviderScope(
      child: MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            backgroundColor: Colors.white,
            body: Center(
              child: RepaintBoundary(
                key: key,
                child: Container(
                  width: 390,
                  color: Colors.white,
                  child: ListView(
                    shrinkWrap: true,
                    children: [PostCard(post: post)],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    /* the avatar is a network image and this harness has no network; that is not what is being
       looked at here */
    t.takeException();

    final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(key));
    await t.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 3);
      try {
        final png = (await image.toByteData(format: ui.ImageByteFormat.png))!;
        File('/tmp/post-liked.png').writeAsBytesSync(
            png.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes));
      } finally {
        image.dispose();
      }
    });
  });
}
