import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/utilities/arabic_digits.dart';

/// The counts line has to read the way the site prints it: Western digits with Arabic words.
///
/// The words are proven where they live - the bundle file itself - because a widget test cannot
/// load the translation assets, and a render that shows fallback keys is a limitation of the
/// harness rather than a fact about the app. The formatter is proven directly.
void main() {
  Map<String, dynamic> bundle(String code) =>
      jsonDecode(File('assets/translations/$code.json').readAsStringSync()) as Map<String, dynamic>;

  test('the bundle carries the three counts words in Arabic', () {
    final ar = bundle('ar-SA');
    expect(ar['followers'], 'متابع');
    expect(ar['following'], 'يتابع');
    expect(ar['posts'], 'منشور');
  });

  test('the ratings words the sheet now uses are the site\'s own', () {
    final ar = bundle('ar-SA');
    expect(ar['reviews'], 'التقييمات');
    expect(ar['No reviews yet'], 'لا يوجد تقييمات');
    expect(ar['Publish review'], 'نشر التقييم');
    expect(ar['Edit review'], 'تعديل التقييم');
    expect(ar["You can't review your own post"], 'لا يمكنك تقييم منشورك الخاص');
  });

  test('counts print exactly what the site\'s abbreviate_count prints', () {
    /* quoted from the site's own function: round, no decimal, «آلاف» and «ملايين», no singular */
    expect(formatCount(5700), '6 آلاف');
    expect(formatCount(999), '999');
    expect(formatCount(13), '13');
    expect(formatCount(0), '0');
    expect(formatCount(1500000), '2 ملايين');
    expect(formatCount(1000000), '1 ملايين');
    expect(toEasternDigits('570'), '٥٧٠');
  });
}
