import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/screens/feed/media_library_screen.dart';

void main() {
  testWidgets('a stream that will not play offers another attempt, not the website', (t) async {
    var taps = 0;
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: MediaUnavailable(attempts: 1, onRetry: () => taps++),
      ),
    ));
    expect(find.byKey(const ValueKey('media-unavailable')), findsOneWidget);
    expect(find.byKey(const ValueKey('media-retry')), findsOneWidget);
    /* nothing here opens a page of the site */
    expect(find.byIcon(Icons.open_in_new), findsNothing);
    await t.tap(find.byKey(const ValueKey('media-retry')));
    expect(taps, 1);
  });

  testWidgets('after a second failure it says the file may have moved', (t) async {
    await t.pumpWidget(const MaterialApp(
      home: Scaffold(body: MediaUnavailable(attempts: 2)),
    ));
    expect(find.text('It failed again. The file may have moved on the site.'), findsOneWidget);
  });
}
