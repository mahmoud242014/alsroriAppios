import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/screens/conversation/call_flow_screen.dart' show callPeer;

/// Who a call is with, resolved from what the chat already knows. The chat carries the other
/// person's name as `name`; a screen opened from a list carries `user_fullname` on the user map.
/// The call screen was handed neither, so it drew a grey circle and no name.
void main() {
  test('the chat\'s own `name` is used when there is no user map', () {
    final p = callPeer(
      conversation: {'user_id': 191, 'name': 'Kemo Kemo', 'user_picture': 'uploads/avatars/a.jpg'},
    );
    expect(p.id, '191');
    expect(p.name, 'Kemo Kemo');
    expect(p.avatar, 'uploads/avatars/a.jpg');
  });

  test('the user map wins when the chat screen was opened from a list', () {
    final p = callPeer(
      conversation: {'user_id': 191, 'name': 'stale'},
      user: {'user_id': 191, 'user_fullname': 'Kemo Kemo', 'user_picture': 'https://x/a.jpg'},
    );
    expect(p.name, 'Kemo Kemo');
    expect(p.avatar, 'https://x/a.jpg');
  });

  test('an empty payload resolves to nothing rather than a blank name that looks like a bug', () {
    final p = callPeer(conversation: {});
    expect(p.id, '');
    expect(p.name, '');
    expect(p.avatar, '');
  });

  test('the id falls back the way the money control does, so both name the same person', () {
    expect(callPeer(conversation: {}, fallbackId: '77').id, '77');
    expect(callPeer(conversation: {'user_id': 5}, fallbackId: '77').id, '5');
  });

  test('a whitespace name is not a name', () {
    final p = callPeer(conversation: {'user_id': 1, 'name': '   ', 'user_name': 'kemo'});
    expect(p.name, 'kemo', reason: 'the handle is better than a blank line');
  });
}
