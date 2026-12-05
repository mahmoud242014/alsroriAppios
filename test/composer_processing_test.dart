import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:network_image_mock/network_image_mock.dart';

import 'package:alsrori_app/screens/feed/feed_screen.dart' show PostCard;
import 'package:alsrori_app/screens/feed/post_composer_screen.dart';
import 'package:alsrori_app/utilities/functions.dart' show isProcessingPost;
import 'package:alsrori_app/utilities/pending_posts.dart';
import 'package:alsrori_app/providers/feed_provider.dart';

/// A video post is accepted by the server before its conversion finishes: the 200 carries
/// processing=true and the post is visible only to its author until that clears. The composer used
/// to report a plain success, so a video that never appeared read as published and fine.
Map<String, dynamic> ok(Map data) => {'statusCode': 200, 'body': {'data': data}};

class _CountingFeed extends FeedNotifier {
  static int builds = 0;
  @override
  FeedState build() {
    builds++;
    return FeedState(posts: const [], loading: false);
  }
}

void main() {
  test('a processing post is recognised in each shape the site uses', () {
    expect(isProcessingPost({'processing': true}), isTrue);
    expect(isProcessingPost({'processing': '1'}), isTrue);
    expect(isProcessingPost({'post_processing': 1}), isTrue);
    expect(isProcessingPost({'is_processing': 'true'}), isTrue);
    expect(isProcessingPost({'processing': false}), isFalse);
    expect(isProcessingPost({'processing': '0'}), isFalse);
    expect(isProcessingPost({'post_id': '1'}), isFalse);
  });

  group('the composer reports a still-processing post as published but not ready', () {
    void wire(Map<String, dynamic> publish) {
      composerApi = (endpoint, {method, body}) async {
        switch (endpoint) {
          case 'feed/modules':
            return ok({'audience_choice': 0});
          case 'feed/composer/options':
            return ok({'feelings': <dynamic>[], 'feeling_values': <dynamic>[], 'can_add_location': false});
          case 'feed/post/publish':
            return publish;
        }
        return {'statusCode': 404, 'body': {}};
      };
    }

    Future<String?> publish(WidgetTester t, ProviderContainer c) async {
      String? result;
      t.view.physicalSize = const Size(800, 1800);
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      await t.pumpWidget(UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  key: const Key('open'),
                  onPressed: () async {
                    result = await Navigator.of(context).push<String>(MaterialPageRoute(
                        builder: (_) => const PostComposerScreen(), fullscreenDialog: true));
                  },
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      ));
      await t.tap(find.byKey(const Key('open')));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField).first, 'hello');
      await t.pump();
      await t.tap(find.text('Post'));
      await t.pumpAndSettle();
      /* the composer schedules two refreshes after a processing publish (10s and 25s) */
      for (var i = 0; i < 3; i++) {
        await t.pump(const Duration(seconds: 10));
      }
      return result;
    }

    testWidgets('processing=true closes the composer with the processing outcome', (t) async {
      await mockNetworkImagesFor(() async {
        wire(ok({'processing': true}));
        final c = ProviderContainer();
        addTearDown(c.dispose);
        expect(await publish(t, c), 'processing');
        /* the site hides a converting post from everyone, its author included: a placeholder is
           left on this device so the publish does not look lost */
        final pending = c.read(pendingPostsProvider);
        expect(pending.length, 1);
        expect(pending.single.post['text_plain'], 'hello');
        c.read(pendingPostsProvider.notifier).clear();
        await t.pump(kPendingPostTtl);
      });
    });

    testWidgets('a finished post still closes with the plain success outcome', (t) async {
      await mockNetworkImagesFor(() async {
        wire(ok({'processing': false}));
        final c = ProviderContainer();
        addTearDown(c.dispose);
        expect(await publish(t, c), 'ok');
        expect(c.read(pendingPostsProvider), isEmpty);
      });
    });

    testWidgets('a post awaiting approval keeps its own outcome', (t) async {
      await mockNetworkImagesFor(() async {
        wire(ok({'pending_approval': true, 'processing': true}));
        final c = ProviderContainer();
        addTearDown(c.dispose);
        expect(await publish(t, c), 'pending');
        c.read(pendingPostsProvider.notifier).clear();
        await t.pump(kPendingPostTtl);
      });
    });
  });

  testWidgets('a processing publish refreshes the feed twice so the real post appears', (t) async {
    await mockNetworkImagesFor(() async {
      _CountingFeed.builds = 0;
      composerApi = (endpoint, {method, body}) async {
        switch (endpoint) {
          case 'feed/modules':
            return ok({'audience_choice': 0});
          case 'feed/composer/options':
            return ok({'feelings': <dynamic>[], 'feeling_values': <dynamic>[], 'can_add_location': false});
          case 'feed/post/publish':
            return ok({'processing': true});
        }
        return {'statusCode': 404, 'body': {}};
      };
      final c = ProviderContainer(overrides: [feedProvider.overrideWith(_CountingFeed.new)]);
      addTearDown(c.dispose);
      c.listen(feedProvider, (_, __) {}); /* keep it alive so an invalidate rebuilds it */
      String? result;
      t.view.physicalSize = const Size(800, 1800);
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      await t.pumpWidget(UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  key: const Key('open'),
                  onPressed: () async {
                    result = await Navigator.of(context).push<String>(MaterialPageRoute(
                        builder: (_) => const PostComposerScreen(), fullscreenDialog: true));
                  },
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      ));
      await t.tap(find.byKey(const Key('open')));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField).first, 'hello');
      await t.pump();
      await t.tap(find.text('Post'));
      await t.pumpAndSettle();
      expect(result, 'processing');
      final before = _CountingFeed.builds;
      await t.pump(const Duration(seconds: 11));
      expect(_CountingFeed.builds, greaterThan(before), reason: 'first refresh lands after 10s');
      final afterFirst = _CountingFeed.builds;
      await t.pump(const Duration(seconds: 15));
      expect(_CountingFeed.builds, greaterThan(afterFirst), reason: 'second refresh lands after 25s');
      c.read(pendingPostsProvider.notifier).clear();
      await t.pump(kPendingPostTtl);
    });
  });
}
