import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/utilities/story_viewer_reaction.dart';

/// The story's views list shows the reaction beside the person who left it.
void main() {
  test('the site flag decides, not whether the keys exist', () {
    /* the site sends the keys empty when there is no reaction */
    expect(
        storyViewerReaction({
          'reaction_key': '',
          'reaction_emoji': '',
          'has_reaction': false
        }).isEmpty,
        isTrue);
    expect(
        storyViewerReaction({
          'reaction_key': '',
          'reaction_emoji': '',
          'has_reaction': '0'
        }).isEmpty,
        isTrue);
  });

  test('a reaction carries its site name and its emoji', () {
    final r = storyViewerReaction(
        {'reaction_key': 'love', 'reaction_emoji': '❤️', 'has_reaction': true});
    expect(r.key, 'love');
    expect(r.emoji, '❤️');
    expect(r.isNotEmpty, isTrue);
    expect(storyViewerReaction({'reaction_key': 'haha', 'has_reaction': 1}).key, 'haha');
    expect(storyViewerReaction({'reaction_emoji': '😮', 'has_reaction': '1'}).emoji, '😮');
  });

  test('a row without the flag, or with nothing to show, answers none', () {
    expect(storyViewerReaction({'user_name': 'x'}).isEmpty, isTrue);
    expect(storyViewerReaction({'reaction_key': 'love'}).isEmpty, isTrue,
        reason: 'no flag means no reaction was reported');
    expect(storyViewerReaction({'has_reaction': true}).isEmpty, isTrue);
    expect(storyViewerReaction(null).isEmpty, isTrue);
    expect(storyViewerReaction('love').isEmpty, isTrue);
  });
}
