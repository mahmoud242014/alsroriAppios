import 'package:flutter_test/flutter_test.dart';
import 'package:alsrori_app/screens/feed/feed_screen.dart';

void main() {
  test('badges follow the post reaction counts, most used first, max three', () {
    expect(postReactionTypes({'reactions': {'like': '1', 'love': '5', 'angry': '2', 'sad': '0', 'wow': '3'}}, null), ['love', 'wow', 'angry']);
  });
  test('per type count fields work when there is no reactions map', () {
    expect(postReactionTypes({'reaction_angry_count': '4', 'reaction_like_count': 1}, null), ['angry', 'like']);
  });
  test('the viewer reaction shows before a reload brings the counts', () {
    expect(postReactionTypes({'reactions_total_count': 1}, 'love'), ['love']);
  });
  test('a total without a breakdown falls back to one like badge, none when empty', () {
    expect(postReactionTypes({'reactions_total_count': 3}, null), ['like']);
    expect(postReactionTypes({'reactions_total_count': 0}, null), isEmpty);
  });
}
