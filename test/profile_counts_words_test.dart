import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/utilities/arabic_digits.dart';

/// The counts line has to read as Arabic: Arabic-Indic digits with Arabic words.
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

  test('counts print Arabic-Indic digits with the Arabic thousands form', () {
    expect(formatCount(5700), '٥,٧ ألف');
    expect(formatCount(13), '١٣');
    expect(formatCount(0), '٠');
    expect(formatCount(1500000), '١,٥ مليون');
  });
}
