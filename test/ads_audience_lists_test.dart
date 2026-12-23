import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:alsrori_app/utilities/ads_api.dart';

void main() {
  test('interests parse to category ids and names', () {
    final data = jsonDecode('{"data":[{"category_id":1,"category_name":"السيارات والمركبات"},{"category_id":7,"category_name":"سفر"}]}');
    final out = parseAdsInterests(Map<String, dynamic>.from(data as Map));
    expect(out.map((e) => e.value), ['1', '7']);
    expect(out.first.label, 'السيارات والمركبات');
  });

  test('cities send name_ar verbatim and keep the country and the search spellings', () {
    final data = jsonDecode('{"data":[{"city_id":4,"country_id":62,"name_ar":"القاهرة","name_en":"Cairo","aliases":"مصر الجديدة","key":"cairo","matches":"القاهرة,Cairo"}]}');
    final out = parseAdsCities(Map<String, dynamic>.from(data as Map));
    expect(out.single.value, 'القاهرة');
    expect(out.single.countryId, '62');
    expect(out.single.search.contains('cairo'), isTrue);
    expect(out.single.search.contains('مصر الجديدة'), isTrue);
  });
}
