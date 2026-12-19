import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

/// A proxy for the app's shell, with none of the app's startup: the dark theme, a body that
/// scrolls, and the floating dock over it. If the grey band under short content is the shell,
/// it shows here.
void main() {
  testWidgets('shell with two short rows', (t) async {
    t.view.physicalSize = const Size(750, 1624);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      theme: ThemeData(brightness: Brightness.dark, scaffoldBackgroundColor: const Color(0xFF18191A)),
      home: const RepaintBoundary(
        key: ValueKey('shot'),
        child: _Shell(),
      ),
    ));
    await t.pump(const Duration(milliseconds: 100));
    final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('shot')));
    await t.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 1.0);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      File('/tmp/shell_proxy.png').writeAsBytesSync(bytes!.buffer.asUint8List());
      // ignore: avoid_print
      print('WROTE /tmp/shell_proxy.png ${image.width}x${image.height}');
    });
  });
}

class _Shell extends StatelessWidget {
  const _Shell();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      extendBody: true,
      appBar: AppBar(title: const Text('الدردشات')),
      body: ListView(children: const [
        ListTile(leading: CircleAvatar(), title: Text('Mahmoud Aliali'), subtitle: Text('نت')),
        ListTile(leading: CircleAvatar(), title: Text('Play Review'), subtitle: Text('JJJ')),
      ]),
      bottomNavigationBar: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        child: Container(
          height: 64,
          decoration: BoxDecoration(color: const Color(0xFF242526), borderRadius: BorderRadius.circular(32)),
        ),
      ),
    );
  }
}
