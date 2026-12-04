import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/screens/conversation/message_values.dart';

void main() {
  test('the voice note cap is read from the system payload', () {
    expect(voiceNotesMaxSeconds({'voice_notes_durtaion': '120'}), 120);
    expect(voiceNotesMaxSeconds({'voice_notes_durtaion': 45}), 45);
  });

  test('a missing, empty or unreadable voice note cap falls back to five minutes', () {
    expect(voiceNotesMaxSeconds({}), 300);
    expect(voiceNotesMaxSeconds({'voice_notes_durtaion': null}), 300);
    expect(voiceNotesMaxSeconds({'voice_notes_durtaion': ''}), 300);
    expect(voiceNotesMaxSeconds({'voice_notes_durtaion': 'abc'}), 300);
    expect(voiceNotesMaxSeconds({'voice_notes_durtaion': '0'}), 300, reason: 'zero makes the player divide by zero');
    expect(voiceNotesMaxSeconds({'voice_notes_durtaion': '-5'}), 300);
  });

  test('reaction counts arrive as strings or numbers', () {
    expect(reactionCountOf('3'), 3);
    expect(reactionCountOf(3), 3);
    expect(reactionCountOf(0), 0);
  });

  test('an unreadable reaction count is zero rather than a crash', () {
    expect(reactionCountOf(null), 0);
    expect(reactionCountOf(''), 0);
    expect(reactionCountOf('n/a'), 0);
    expect(reactionCountOf(<String, dynamic>{}), 0);
  });
}
