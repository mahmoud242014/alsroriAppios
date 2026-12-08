import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/utilities/story_viewer_reaction.dart';

/// The story's views list shows the reaction beside the person who left it.
void main() {
  test('a plain reaction string is read', () {
    expect(storyViewerReaction({'user_name': 'x', 'reaction': 'love'}), 'love');
    expect(storyViewerReaction({'reaction_type': 'haha'}), 'haha');
    expect(storyViewerReaction({'react': 'like'}), 'like');
  });

  test('a nested reaction object is read from its own keys', () {
    expect(storyViewerReaction({'reaction': {'emoji': '❤️'}}), '❤️');
    expect(storyViewerReaction({'reaction': {'name': 'love'}}), 'love');
    expect(storyViewerReaction({'reaction': {'type': 'sad'}}), 'sad');
  });

  test('a row without a reaction answers empty, never a placeholder', () {
    expect(storyViewerReaction({'user_name': 'x'}), '');
    expect(storyViewerReaction({'reaction': ''}), '');
    expect(storyViewerReaction({'reaction': '   '}), '');
    expect(storyViewerReaction({'reaction': {}}), '');
    expect(storyViewerReaction(null), '');
    expect(storyViewerReaction('love'), '');
  });
}
