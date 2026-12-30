import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/screens/feed/reactors_sheet.dart';

import 'support/app_fonts.dart';

/// The reactors sheet as the phone draws it, light and dark: it is a sheet on the app's own
/// surface, so it has to follow the theme like every other sheet.
Map<String, dynamic> person(int id, String r) => {
      'user_id': id,
      'user_name': 'u$id',
      'user_firstname': 'F$id',
      'user_lastname': 'L',
      'user_fullname': id.isOdd ? 'اسم $id' : 'Person $id',
      'user_picture': '',
      'reaction': r,
    };

void main() {
  setUpAll(() async {
    await loadAppFonts();
    await loadIconFont();
  });

  Future<void> shot(WidgetTester t, {required bool dark, required String file}) async {
    t.view.physicalSize = const Size(412 * 2, 700 * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    debugReactorsApi = (e, q) async => {
          'statusCode': 200,
          'body': {
            'data': [person(1, 'like'), person(2, 'love'), person(3, 'haha')],
            'has_more': false,
          }
        };
    await t.pumpWidget(Directionality(
      textDirection: TextDirection.rtl,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: dark ? ThemeData.dark() : ThemeData.light(),
        home: Scaffold(
          body: RepaintBoundary(
            key: const ValueKey('frame'),
            child: const ReactorsSheet(
                postId: '27', counts: {'like': 3, 'love': 1, 'haha': 1}),
          ),
        ),
      ),
    ));
    for (var i = 0; i < 30 && find.byKey(const Key('reactor_badge_1_like')).evaluate().isEmpty; i++) {
      await t.pump(const Duration(milliseconds: 40));
    }
    await t.pump(const Duration(milliseconds: 200));
    /* the reaction pictures are Image.memory copies of the site's own files: they decode off the
       frame, so a capture taken too early shows the empty circle instead of the picture. Precache
       them the way the running app's image cache does. */
    await t.runAsync(() async {
      for (final element in find.byType(Image).evaluate().toList()) {
        final image = (element.widget as Image).image;
        await precacheImage(image, element);
      }
    });
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('frame')));
    await t.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2.0);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await File(file).writeAsBytes(bytes!.buffer.asUint8List());
    });
    debugReactorsApi = null;
  }

  testWidgets('reactors sheet light', (t) async {
    await shot(t, dark: false, file: '/downloads/reactors_light_after.png');
  });

  testWidgets('reactors sheet dark', (t) async {
    await shot(t, dark: true, file: '/downloads/reactors_dark_after.png');
  });
}
