import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:alsrori_app/screens/feed/crop_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

Future<Uint8List> _png(int w, int h) async {
  final rec = ui.PictureRecorder();
  final c = Canvas(rec);
  c.drawRect(Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()), Paint()..color = Colors.teal);
  c.drawCircle(Offset(w / 2, h / 2), h / 4, Paint()..color = Colors.orange);
  final img = await rec.endRecording().toImage(w, h);
  return (await img.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
}

Future<Uint8List?> _run(WidgetTester t, Uint8List src, double ratio, bool circle, {String? shot}) async {
  Uint8List? out;
  final key = GlobalKey();
  await t.binding.setSurfaceSize(const Size(400, 800));
  await t.pumpWidget(RepaintBoundary(
    key: key,
    child: MaterialApp(
      home: Builder(builder: (c) => Scaffold(body: TextButton(onPressed: () async => out = await Navigator.push<Uint8List>(c, MaterialPageRoute(builder: (_) => CropScreen(image: src, aspectRatio: ratio, circle: circle))), child: const Text('go')))),
    ),
  ));
  await t.tap(find.text('go'));
  await t.pumpAndSettle();
  for (var i = 0; i < 6; i++) {
    await t.runAsync(() => Future.delayed(const Duration(seconds: 1)));
    await t.pump(const Duration(milliseconds: 200));
  }
  if (shot != null) {
    final b = key.currentContext!.findRenderObject() as RenderRepaintBoundary;
    final bytes = await t.runAsync(() async => (await (await b.toImage(pixelRatio: 1.5)).toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List());
    File(shot).writeAsBytesSync(bytes!);
  }
  await t.tap(find.byKey(const ValueKey('crop-done')));
  await t.runAsync(() => Future.delayed(const Duration(seconds: 3)));
  await t.pumpAndSettle();
  return out;
}

void main() {
  testWidgets('avatar crop is square and passes the 150px minimum', (t) async {
    final src = await t.runAsync(() => _png(800, 600));
    final out = await _run(t, src!, 1, true, shot: '/tmp/crop_avatar.png');
    expect(out, isNotNull);
    final s = (await t.runAsync(() => decodedImageSize(out!)))!;
    expect(s.width, s.height);
    expect(cropMinimumError(s, avatar: true), isNull);
  });

  testWidgets('cover crop keeps 1296:360 ratio and reports its real output size', (t) async {
    final src = await t.runAsync(() => _png(2000, 1200));
    final out = await _run(t, src!, 1296 / 360, false, shot: '/tmp/crop_cover.png');
    expect(out, isNotNull);
    final s = (await t.runAsync(() => decodedImageSize(out!)))!;
    expect((s.width / s.height - 1296 / 360).abs() < 0.05, isTrue, reason: '$s');
    expect(s.width >= 1296 && s.height >= 360, isTrue, reason: 'cover below site minimum: $s');
    // ignore: avoid_print
    print('cover output ${s.width.toInt()}x${s.height.toInt()} (site minimum 1296x360 when its limit is on)');
  });

  test('minimum-size rule', () {
    expect(cropMinimumError(const Size(149, 300), avatar: true), isNotNull);
    expect(cropMinimumError(const Size(150, 150), avatar: true), isNull);
    expect(cropMinimumError(const Size(100, 30), avatar: false), isNull);
  });
}
