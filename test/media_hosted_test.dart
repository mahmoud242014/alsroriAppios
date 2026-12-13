import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/screens/feed/media_library_screen.dart';

void main() {
  testWidgets('a YouTube movie says where it is hosted instead of opening the site', (t) async {
    await t.pumpWidget(const MaterialApp(
      home: Scaffold(body: HostedVideoNotice(provider: 'youtube', videoId: 'dQw4w9WgXcQ')),
    ));
    expect(find.byKey(const ValueKey('media-hosted-notice')), findsOneWidget);
    expect(find.textContaining('YouTube'), findsOneWidget);
    /* nothing here is a link off to a page of the site */
    expect(find.byIcon(Icons.open_in_new), findsNothing);
  });

  testWidgets('an embed the site could not identify is named plainly', (t) async {
    await t.pumpWidget(const MaterialApp(
      home: Scaffold(body: HostedVideoNotice(provider: '', videoId: '')),
    ));
    expect(find.text('This video is hosted on another site and cannot be played in the app yet.'),
        findsOneWidget);
  });
}
