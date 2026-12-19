import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/screens/feed/reels_screen.dart';
import 'package:alsrori_app/utilities/live_api.dart';
import 'package:alsrori_app/widgets/tab_navigator.dart';

/// The reels section keeps the dock; a reel opened as a media route still takes the whole screen.
///
/// The mechanism is one wrapper: a screen that wraps itself in HidesDock raises homeFullScreen, and
/// the shell's dock is drawn off that. So the section must not register a hider, and the route must.
Map<String, dynamic> wrap(Object? data) => {
      'statusCode': 200,
      'body': {'status': 'success', 'data': data}
    };

void main() {
  setUp(() {
    liveGet = (p, q) async => wrap({'live_now': [], 'top': [], 'following': [], 'total': 0});
  });

  testWidgets('the reels section does not hide the dock', (t) async {
    homeFullScreen.value = false;
    await t.pumpWidget(const MaterialApp(home: ReelsScreen()));
    await t.pump();
    await t.pump(const Duration(milliseconds: 50));
    expect(homeFullScreen.value, isFalse,
        reason: 'the reels tab keeps the bottom bar, so the section must not raise the full-screen gate');
  });

  testWidgets('a reel opened as a media route still hides it', (t) async {
    homeFullScreen.value = false;
    await t.pumpWidget(const MaterialApp(home: ReelsScreen(hideDock: true)));
    await t.pump();
    await t.pump(const Duration(milliseconds: 50));
    expect(homeFullScreen.value, isTrue,
        reason: 'a reel opened from a post is a media route: the picture takes the whole screen');
  });
}
