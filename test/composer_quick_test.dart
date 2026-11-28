import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:network_image_mock/network_image_mock.dart';
import 'package:alsrori_app/screens/feed/feed_screen.dart';
import 'package:alsrori_app/screens/feed/post_composer_screen.dart';

void main() {
  for (final k in ['photo', 'video', 'poll']) {
    testWidgets('quick action "$k" opens the composer with its own initialAction', (tester) async {
      await mockNetworkImagesFor(() async {
        await tester.pumpWidget(const ProviderScope(
          child: MaterialApp(home: Scaffold(body: PostComposerBar())),
        ));
        await tester.tap(find.byKey(Key('composer_quick_$k')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        final screen = tester.widget<PostComposerScreen>(find.byType(PostComposerScreen));
        expect(screen.initialAction, k);
        tester.takeException();
      });
    });
  }
  testWidgets('pill opens the plain composer', (tester) async {
    await mockNetworkImagesFor(() async {
      await tester.pumpWidget(const ProviderScope(
        child: MaterialApp(home: Scaffold(body: PostComposerBar())),
      ));
      await tester.tap(find.text("What's on your mind?"));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.widget<PostComposerScreen>(find.byType(PostComposerScreen)).initialAction, isNull);
      tester.takeException();
    });
  });
}
