import 'package:flutter_test/flutter_test.dart';
import 'package:alsrori_app/widgets/post_card.dart';

String t(String k) => k;

void main() {
  test('uses the formatted strings the site sends', () {
    final post = {
      'comments': '3',
      'comments_formatted': '1.2K',
      'views': '45',
      'views_formatted': '45',
      'reviews_count': '0',
      'reviews_count_formatted': '0',
    };
    expect(postStatsLine(post, t), '1.2K Comments · 45 Views · 0 Reviews');
  });

  test('falls back to the raw counts when a formatted string is missing', () {
    final post = {'comments': '7', 'views': '120', 'reviews_count': '2'};
    expect(postStatsLine(post, t), '7 Comments · 120 Views · 2 Reviews');
  });

  test('a post with no counters at all reads as zeros, never as blank', () {
    expect(postStatsLine(const {}, t), '0 Comments · 0 Views · 0 Reviews');
    expect(postStatsLine({'comments_formatted': '  '}, t), '0 Comments · 0 Views · 0 Reviews');
  });

  test('Arabic counts the noun: dual, then a plain zero', () {
    final ar = {
      'comments': '2',
      'views': '0',
      'reviews_count': '0',
    };
    String tAr(String k) => const {
          'comment two': 'تعليقان',
          'comment none': 'لا تعليقات',
          'view none': 'لا مشاهدات',
          'review none': 'لا تقييمات',
          'Comments': 'التعليقات',
          'Views': 'المشاهدات',
          'Reviews': 'التقييمات',
        }[k] ??
        k;
    expect(postStatsLine(ar, tAr, arabic: true), 'تعليقان · لا مشاهدات · لا تقييمات');
  });

  test('the site order is comments, views, reviews', () {
    final line = postStatsLine({'comments': '1', 'views': '2', 'reviews_count': '3'}, t);
    expect(line.indexOf('Comments') < line.indexOf('Views'), isTrue);
    expect(line.indexOf('Views') < line.indexOf('Reviews'), isTrue);
  });
}
