import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/screens/feed/feed_screen.dart' show PendingPostCard;
import 'package:alsrori_app/utilities/pending_posts.dart';

/// The site converts a video before showing it anywhere, its author's profile included, so the
/// app keeps a local placeholder for a post it just published with processing=true.
void main() {
  testWidgets('a pending post is shown as Processing and expires on its own', (t) async {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    c.read(pendingPostsProvider.notifier).add({'text_plain': 'my new video', 'post_author_name': 'Me'});
    await t.pumpWidget(UncontrolledProviderScope(
      container: c,
      child: MaterialApp(
        home: Scaffold(
          body: Consumer(builder: (context, ref, _) {
            final pending = ref.watch(pendingPostsProvider);
            return Column(children: [
              for (final p in pending) PendingPostCard(key: ValueKey(p.id), post: p.post),
            ]);
          }),
        ),
      ),
    ));
    await t.pump();
    expect(find.byKey(const Key('pending_post_label')), findsOneWidget);
    expect(find.text('my new video'), findsOneWidget);
    /* it disappears by itself, so a placeholder never outlives a failed conversion */
    await t.pump(kPendingPostTtl + const Duration(seconds: 1));
    expect(find.byKey(const Key('pending_post_label')), findsNothing);
    expect(c.read(pendingPostsProvider), isEmpty);
  });

  test('adding and clearing keeps the list consistent', () {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    final n = c.read(pendingPostsProvider.notifier);
    n.add({'text_plain': 'a'});
    n.add({'text_plain': 'b'});
    expect(c.read(pendingPostsProvider).length, 2);
    n.remove(c.read(pendingPostsProvider).first.id);
    expect(c.read(pendingPostsProvider).single.post['text_plain'], 'b');
    n.clear();
    expect(c.read(pendingPostsProvider), isEmpty);
  });
}
