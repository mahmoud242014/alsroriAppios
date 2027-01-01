import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/utilities/live_people.dart';

/// The owner's complaint: a room with three people listed one. The site's viewers answer and the
/// room's own member list are merged, so nobody inside is missing and nobody is listed twice.
void main() {
  test('a member the viewers answer did not carry is added once', () {
    final people = mergeRoomPeople(
      [
        {'user_id': '1', 'name': 'Test Viewer One', 'picture': 'p1'},
      ],
      [
        {'user_id': '1', 'name': 'Test Viewer One', 'mode': 'viewer'},
        {'user_id': '2', 'name': 'Test Guest Two', 'picture': 'p2', 'mode': 'guest'},
      ],
    );
    expect(people.length, 2);
    expect(people.map((p) => p['user_id']), ['1', '2']);
    expect(people[0]['picture'], 'p1', reason: 'the viewers answer keeps its own picture');
    expect(people[1]['mode'], 'guest');
  });

  test('a person with no id is not invented into the list', () {
    final people = mergeRoomPeople(const [], [
      {'name': 'no id'},
      {'user_id': '3', 'name': 'Test Member Three'},
    ]);
    expect(people.map((p) => p['user_id']), ['3']);
  });

  test('an empty room is an empty list, not a blank row', () {
    expect(mergeRoomPeople(const [], const []), isEmpty);
  });
}
