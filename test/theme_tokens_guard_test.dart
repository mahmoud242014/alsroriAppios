import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// A guard, not a rule: it counts the screen files that name a colour themselves instead of
/// reading a role from [AppTokens], and fails when the number grows. The baseline is the list
/// still to convert; nothing new may join it.
void main() {
  test('no screen names its own surface or text colour', () {
    final literal = RegExp(r'Colors\.(white|black)');
    var files = 0, hits = 0;
    final open = <String>[];
    for (final entity in Directory('lib/screens').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final text = entity.readAsStringSync();
      final found = literal.allMatches(text).length;
      if (found == 0) continue;
      files++;
      hits += found;
      open.add('${entity.path} ($found)');
    }
    // ignore: avoid_print
    print('literal colour screens: $files files, $hits places');
    // ignore: avoid_print
    if (open.isNotEmpty) print(open.join(', '));
    expect(files, lessThanOrEqualTo(53),
        reason: 'a screen started naming its own colour again: ${open.join(', ')}');
  });
}
