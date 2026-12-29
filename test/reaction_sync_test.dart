import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/widgets/reaction_sync.dart';

/// A list that has not been re-read keeps saying the viewer reacted. These are the cases that
/// decide whether a rebuild may overwrite what the server already confirmed.
void main() {
  test('the same post rebuilt keeps the confirmed state', () {
    expect(
        shouldTakeReactionFromPost(
          oldReacted: true,
          oldReaction: 'love',
          newReacted: true,
          newReaction: 'love',
          busy: false,
          late: false,
          unknown: false,
        ),
        isFalse,
        reason: 'a stale copy must not put back a reaction the server confirmed removed');
  });

  test('a post whose reaction fields changed is taken', () {
    expect(
        shouldTakeReactionFromPost(
          oldReacted: false,
          oldReaction: null,
          newReacted: true,
          newReaction: 'haha',
          busy: false,
          late: false,
          unknown: false,
        ),
        isTrue);
    expect(
        shouldTakeReactionFromPost(
          oldReacted: true,
          oldReaction: 'love',
          newReacted: true,
          newReaction: 'haha',
          busy: false,
          late: false,
          unknown: false,
        ),
        isTrue,
        reason: 'the viewer switching reaction is a real change');
  });

  test('a request in flight, a late answer or an unknown answer never syncs', () {
    bool call({bool busy = false, bool late = false, bool unknown = false}) =>
        shouldTakeReactionFromPost(
          oldReacted: false,
          oldReaction: null,
          newReacted: true,
          newReaction: 'love',
          busy: busy,
          late: late,
          unknown: unknown,
        );
    expect(call(busy: true), isFalse);
    expect(call(late: true), isFalse);
    expect(call(unknown: true), isFalse);
    expect(call(), isTrue);
  });
}
