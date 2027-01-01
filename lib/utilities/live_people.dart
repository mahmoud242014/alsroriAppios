/// Who is inside a live room, as one list.
///
/// The site answers two things: `live/viewers` for the people watching, and the room read's own
/// `members`, which carries everyone inside with a picture and whether they are a guest. The
/// viewers answer can be shorter than the room (a viewer who joined after it was read, a guest who
/// is not counted as a viewer), which is why the host's list showed one person in a room with
/// three. Both are merged by user id: nobody is listed twice, and nobody inside is missing.
List<Map> mergeRoomPeople(List<Map> viewers, List<Map> members) {
  final out = <Map>[];
  final seen = <String>{};
  for (final v in viewers) {
    final id = '${v['user_id'] ?? ''}';
    if (id.isNotEmpty && !seen.add(id)) continue;
    out.add(Map<String, dynamic>.from(v));
  }
  for (final m in members) {
    final id = '${m['user_id'] ?? ''}';
    if (id.isEmpty || !seen.add(id)) continue;
    out.add({
      'user_id': id,
      'name': '${m['name'] ?? m['user_name'] ?? ''}',
      'picture': '${m['picture'] ?? ''}',
      'mode': '${m['mode'] ?? 'viewer'}',
    });
  }
  return out;
}
