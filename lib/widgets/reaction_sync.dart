/// Whether a rebuild of a post card may take its reaction state from the post it was handed.
///
/// The post a list hands a card is a copy, and a list that has not been re-read keeps saying the
/// viewer reacted even after they took the reaction off. Re-syncing from that copy after the server
/// already confirmed the change puts the reaction back the moment anything rebuilds the card, which
/// is why a second tap on a reaction looked like it did nothing. So a rebuild may only replace the
/// confirmed state when the post's own reaction fields actually changed, and never while a request
/// is in flight or its answer is unknown.
bool shouldTakeReactionFromPost({
  required bool? oldReacted,
  required String? oldReaction,
  required bool? newReacted,
  required String? newReaction,
  required bool busy,
  required bool late,
  required bool unknown,
}) {
  if (busy || late || unknown) return false;
  return oldReacted != newReacted || oldReaction != newReaction;
}
