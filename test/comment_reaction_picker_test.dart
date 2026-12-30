import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:alsrori_app/widgets/post_engagement.dart';

/// A comment's reaction is the full picker, not a like button. He can pick any type the site has,
/// the pick comes back in the label, and picking the one already there takes it off.
void main() {
  late List<Map<String, dynamic>> writes;

  setUp(() {
    writes = [];
    reactSender = (path, body) async {
      writes.add({'path': path, ...body});
      return {'statusCode': 200, 'body': {'status': 'success'}};
    };
  });

  tearDown(() {
    reactSender = (path, body) async => {'statusCode': 200};
  });

  Map<String, dynamic> comment({bool reacted = false, String reaction = 'like', int total = 0}) => {
        'comment_id': 31,
        'text': 'hello',
        'i_react': reacted,
        'i_reaction': reaction,
        'reactions_total_count': total,
        'author_name': 'Sam',
      };

  /// The comment action row, hosted the way the sheet hosts it.
  Widget host(Map<String, dynamic> c) => MaterialApp(
        home: Scaffold(
          body: CommentActions(comment: c, onReply: () {}),
        ),
      );

  testWidgets('tapping the control opens the full picker, not a like', (t) async {
    await t.pumpWidget(host(comment()));
    await t.tap(find.byKey(const ValueKey('cl-31')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    expect(find.byKey(const Key('reaction_strip_barrier')), findsOneWidget);
    for (final type in ['like', 'love', 'haha', 'wow', 'sad', 'angry', 'yay']) {
      expect(find.byKey(Key('reaction_item_$type')), findsOneWidget, reason: '$type must be pickable');
    }
  });

  testWidgets('picking Love sends Love, not a like, and the comment shows it', (t) async {
    await t.pumpWidget(host(comment()));
    await t.tap(find.byKey(const ValueKey('cl-31')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    await t.tap(find.byKey(const Key('reaction_item_love')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    expect(writes.length, 1);
    expect(writes.single['path'], 'feed/comment/react');
    expect(writes.single['reaction'], 'love');
    expect(writes.single.containsKey('remove'), isFalse);
    expect(find.textContaining('Love'), findsWidgets);
    /* let the picker's own hide delay finish so no timer outlives the tree */
    await t.pump(const Duration(seconds: 6));
  });

  testWidgets('picking the reaction already on the comment takes it off', (t) async {
    await t.pumpWidget(host(comment(reacted: true, reaction: 'love', total: 3)));
    /* the summary row draws the site's own picture plus the count, not a word */
    expect(find.byKey(const ValueKey('crs-icon-love')), findsOneWidget);
    expect(find.byKey(const ValueKey('crs-total')), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('cl-31')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    await t.tap(find.byKey(const Key('reaction_item_love')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    expect(writes.single['remove'], '1');
    expect(writes.single.containsKey('reaction'), isFalse);
    expect(find.byKey(const ValueKey('crs-icon-love')), findsNothing);
  });

  testWidgets('a refused write puts the old reaction back', (t) async {
    reactSender = (path, body) async => {'statusCode': 500};
    await t.pumpWidget(host(comment(reacted: true, reaction: 'haha', total: 2)));
    await t.tap(find.byKey(const ValueKey('cl-31')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    await t.tap(find.byKey(const Key('reaction_item_angry')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    expect(find.byKey(const ValueKey('crs-icon-haha')), findsOneWidget);
    expect(find.byKey(const ValueKey('crs-total')), findsOneWidget);
  });
}
