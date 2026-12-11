import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/utilities/story_viewer_reaction.dart';

void main() {
  test('reactions_list is read as every reaction the row holds', () {
    final list = storyViewerReactions({
      'reactions_count': 2,
      'reactions_list': [
        {'key': 'love', 'emoji': '❤️'},
        {'key': 'haha', 'emoji': '😆'},
      ],
    });
    expect(list.length, 2);
    expect(list.first.key, 'love');
    expect(list.last.emoji, '😆');
    expect(storyViewerReactionCount({'reactions_count': '2'}), 2);
  });

  test('a row with only the single pair still shows it', () {
    final list = storyViewerReactions({'has_reaction': 1, 'reaction_key': 'like', 'reaction_emoji': '👍'});
    expect(list.single.key, 'like');
  });

  test('a row with nothing carries nothing', () {
    expect(storyViewerReactions({'has_reaction': 0, 'reaction_key': '', 'reaction_emoji': ''}), isEmpty);
    expect(storyViewerReactions({}), isEmpty);
    expect(storyViewerReactions(null), isEmpty);
  });

  test('an empty reactions_list falls back to the single pair', () {
    final list = storyViewerReactions({
      'reactions_list': [],
      'has_reaction': 1,
      'reaction_key': 'love',
    });
    expect(list.single.key, 'love');
  });
}
