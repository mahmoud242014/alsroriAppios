import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// A guard, not a rule: it counts the places that draw a server field inside a Text without
/// passing it through the shared cleaner, and fails when the number grows. The remaining ones are
/// the batch still to convert; nothing new may join them.
void main() {
  test('no new screen draws raw server text', () {
    final draws = RegExp(r"Text\([^;\n]*\['[a-z_]+'\]");
    final guard = RegExp(
        r'cleanServerText|decodeHtmlEntities|plainText|decodeHtml\(|stripTags|moneyText|moneyWith|moneyIsolated|adsValue|adsMoney|_s\(|String _s\b|_t\(|serverMoneyText');
    var sites = 0, guarded = 0;
    final open = <String>[];
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final text = entity.readAsStringSync();
      final hits = draws.allMatches(text).length;
      if (hits == 0) continue;
      sites += hits;
      if (guard.hasMatch(text)) {
        guarded += hits;
      } else {
        open.add('${entity.path} ($hits)');
      }
    }
    // ignore: avoid_print
    print('server text sites: $sites, cleaned: $guarded, open: ${sites - guarded} in ${open.length} files');
    expect(sites - guarded, lessThanOrEqualTo(17),
        reason: 'a new screen draws raw server text: ${open.join(', ')}');
  });
}
