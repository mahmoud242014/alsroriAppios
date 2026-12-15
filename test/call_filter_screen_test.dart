import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:alsrori_app/screens/conversation/call_screen.dart';
import 'package:alsrori_app/utilities/call_filters.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app_fonts.dart';

void main() {
  setUpAll(() async {
    await loadAppFonts();
    final root = Platform.environment['FLUTTER_ROOT'];
    if (root == null) return;
    final icons = File(
        '$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
    final bytes = icons.readAsBytesSync();
    final loader = FontLoader('MaterialIcons')
      ..addFont(Future.value(ByteData.sublistView(bytes)));
    await loader.load();
  });

  testWidgets(
      'filters appear only with a working camera path and selecting a look changes its fixture',
      (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(360, 780);
    addTearDown(t.view.reset);
    final ready = ValueNotifier<bool>(false);
    final selected = ValueNotifier<CallLook>(lookByKey('none'));
    const capture = ValueKey('capture');
    const side = 48;
    final rgb = Uint8List.fromList([
      for (var y = 0; y < side; y++)
        for (var x = 0; x < side; x++) ...[
          220 - y * 2,
          50 + x * 3,
          112 + y,
          255
        ],
    ]);
    final gray = applyCallLook(rgb, side, side, lookByKey('bw'));
    expect(gray.first, gray[1]);
    expect(gray.first, gray[2]);
    expect(rgb.first, isNot(rgb[1]));

    Future<ui.Image> decode(Uint8List pixels) async {
      final buffer = await ui.ImmutableBuffer.fromUint8List(pixels);
      final descriptor = ui.ImageDescriptor.raw(buffer,
          width: side, height: side, pixelFormat: ui.PixelFormat.rgba8888);
      final codec = await descriptor.instantiateCodec();
      final result = (await codec.getNextFrame()).image;
      codec.dispose();
      descriptor.dispose();
      buffer.dispose();
      return result;
    }

    final original = (await t.runAsync(() => decode(rgb)))!;
    final monochrome = (await t.runAsync(() => decode(gray)))!;
    addTearDown(original.dispose);
    addTearDown(monochrome.dispose);

    await t.pumpWidget(MaterialApp(
      theme: ThemeData.dark().copyWith(
          textTheme: ThemeData.dark().textTheme.apply(fontFamily: 'Tajawal')),
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: RepaintBoundary(
          key: capture,
          child: CallScreen(
            peerName: 'مكالمة تجريبية',
            peerAvatar: '',
            kind: CallKind.video,
            stage: CallStage.connected,
            initialCameraOn: true,
            filterReady: ready,
            onLook: (look) => selected.value = look,
            remoteBuilder: () => RawImage(image: original, fit: BoxFit.cover),
            localBuilder: () => ValueListenableBuilder<CallLook>(
              valueListenable: selected,
              builder: (_, look, __) => RawImage(
                key: const ValueKey('fixture-local-preview'),
                image: look.isNone ? original : monochrome,
                fit: BoxFit.cover,
              ),
            ),
          ),
        ),
      ),
    ));
    expect(find.byKey(const ValueKey('call_filters')), findsNothing);
    ready.value = true;
    await t.pump();
    final bw = find.byKey(const ValueKey('call_filter_bw'));
    final strip = t.getRect(find.byKey(const ValueKey('call_filters')));
    for (final look in kOfferedLooks) {
      final bounds = t.getRect(find.byKey(ValueKey('call_filter_${look.key}')));
      expect(bounds.left, greaterThanOrEqualTo(strip.left), reason: look.key);
      expect(bounds.right, lessThanOrEqualTo(strip.right), reason: look.key);
    }
    await t.tap(bw);
    await t.pump(const Duration(milliseconds: 250));
    expect(selected.value.key, 'bw');
    expect(t.widget<ChoiceChip>(bw).selected, isTrue);
    expect(
        t
            .widget<RawImage>(
                find.byKey(const ValueKey('fixture-local-preview')))
            .image,
        same(monochrome));
    expect(t.takeException(), isNull);

    final path = Platform.environment['CALL_FILTER_RENDER'];
    if (path != null && path.isNotEmpty) {
      final boundary =
          t.renderObject<RenderRepaintBoundary>(find.byKey(capture));
      await t.runAsync(() async {
        final image = await boundary.toImage();
        try {
          final png = (await image.toByteData(format: ui.ImageByteFormat.png))!;
          File(path).writeAsBytesSync(
              png.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes));
        } finally {
          image.dispose();
        }
      });
    }
    await t.pumpWidget(const SizedBox.shrink());
    ready.dispose();
    selected.dispose();
  });
}
