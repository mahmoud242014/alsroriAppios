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

  test('a row that names no reaction answers none', () {
    expect(storyViewerReaction({'user_name': 'x'}).isEmpty, isTrue);
    expect(storyViewerReaction({'has_reaction': true}).isEmpty, isTrue,
        reason: 'the flag alone names nothing to draw');
    expect(storyViewerReaction(null).isEmpty, isTrue);
    expect(storyViewerReaction('love').isEmpty, isTrue);
  });

  /* Device evidence: the viewers sheet listed two viewers with no reaction beside either name
     while the story carried a heart, and the site's rows name the reaction without the flag. So
     a row that names a reaction has one; only an explicit false flag says there is none. */
  test('a named reaction counts even when the row carries no flag', () {
    expect(storyViewerReaction({'reaction_key': 'love'}).key, 'love');
    expect(storyViewerReaction({'reaction_emoji': '\u2764'}).emoji, '\u2764');
    expect(storyViewerReaction({'reaction': 'love'}).key, 'love');
    final m = storyViewerReaction({
      'reaction': {'key': 'love', 'emoji': '\u2764'}
    });
    expect(m.key, 'love');
    expect(m.emoji, '\u2764');
    expect(storyViewerReaction({'has_reaction': 0, 'reaction_key': 'love'}).isEmpty, isTrue,
        reason: 'an explicit false is the site stating there is no reaction');
  });
}
