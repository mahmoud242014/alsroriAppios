import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The owner's rule: every Arabic word in the interface is formal Arabic. Egyptian dialect is not
/// allowed in the bundle, and a build must never go out carrying it. This test is the gate, so a
/// new line written in dialect fails here instead of on his phone.
///
/// It reads the bundle straight off disk rather than through the localization delegate, so it sees
/// the words a translator would see, in every key, whether or not a screen shows them today.
const _dialect = [
  'مش', 'مفيش', 'تاني', 'لسه', 'لسة', 'كده', 'كدا', 'ده', 'دي', 'دا', 'بقى',
  'حاجة', 'عشان', 'عايز', 'عاوز', 'عايزة', 'عاوزة', 'ازاي', 'إزاي', 'ايه',
  'إيه', 'فين', 'ليه', 'دلوقتي', 'برضه', 'بردو', 'كويس', 'معلش', 'شوية',
  'كتير', 'بس', 'اللي', 'بتاع', 'بتاعت', 'بتوع', 'جوه', 'بره', 'ورا',
  'بعدين', 'خالص', 'أوي', 'اوي', 'يلا', 'طب', 'أهو', 'اهو', 'متمش', 'متمّش',
  'مقفول', 'مقفولة', 'شغال', 'شغالة', 'ماشي', 'طيب', 'مين', 'إمتى', 'امتى',
  'زي', 'خلاص', 'هات', 'خد', 'خدي', 'اشتري', 'ليك', 'ليكي', 'ينفعش',
  'منفعش', 'معرفش', 'دوس', 'هدوس', 'جرب', 'جربي', 'بتستنى', 'هيشوف',
  'هيشوفه', 'هيعمل', 'هتاخد', 'هتفتح', 'بيقفل', 'بيفتح', 'بيحصل', 'بيعمل',
  'بتعمل', 'بياخد', 'بتاخد', 'اترفض', 'اتحفظ', 'اترفع', 'اتنشر', 'هيتزامن',
  'بيقف', 'يتعمل', 'بتعملوا', 'أول ما',
];

/// A marker only counts as a whole word: «بس» inside «بستان» is not dialect, and «ده» inside
/// «دهاء» is not either. Arabic letters on both sides cancel the match.
final _pattern = RegExp(
  '(?<![\\u0621-\\u064A])(${_dialect.map(RegExp.escape).join('|')})(?![\\u0621-\\u064A])',
);

final _arabic = RegExp('[\\u0621-\\u064A]');

Map<String, dynamic> _read(String path) =>
    Map<String, dynamic>.from(jsonDecode(File(path).readAsStringSync()) as Map);

void main() {
  test('no line in the Arabic bundle is Egyptian dialect', () {
    final ar = _read('assets/translations/ar-SA.json');
    final offenders = <String>[];
    ar.forEach((key, value) {
      if (value is! String || !_arabic.hasMatch(value)) return;
      final hit = _pattern.firstMatch(value);
      if (hit != null) offenders.add('$key => $value (${hit.group(0)})');
    });
    expect(offenders, isEmpty,
        reason: 'formal Arabic only:\n${offenders.join('\n')}');
  });
}
