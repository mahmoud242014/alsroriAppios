/// What POST chat/reactions/react should be told for this tap.
///
/// The site takes `do: react|unreact`. Tapping the reaction you already have removes it; tapping any
/// other reaction (including a different one of your own) sets it.
String reactionActionFor({
  required bool iReact,
  required String? iReaction,
  required String reaction,
}) {
  return (iReact && iReaction == reaction) ? 'unreact' : 'react';
}
