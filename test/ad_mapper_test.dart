import 'package:flutter_test/flutter_test.dart';
import 'package:alsrori_app/utilities/ad_mapper.dart';

void main() {
  test('valid ad maps with plain text and https media', () {
    final m = mapPlacementAd({'campaign_id': 11, 'advertiser_name': 'A', 'title': 'T', 'description': 'D', 'image': 'https://x/y.jpg', 'video': '', 'url': 'https://e.x/'})!;
    expect(m['id'], 'campaign-11');
    expect(m['image'], 'https://x/y.jpg');
    expect(m['url'], 'https://e.x/');
  });
  test('html is stripped, javascript/data/relative urls become empty', () {
    final m = mapPlacementAd({'campaign_id': 1, 'title': '<b>Hi</b><script>x</script>', 'image': 'javascript:alert(1)', 'url': 'data:text/html,hi', 'video': '/relative.mp4'})!;
    expect(m['title'].contains('<'), false);
    expect(m['image'], '');
    expect(m['url'], '');
    expect(m['video'], '');
  });
  test('empty creative, missing id, wrong types are dropped', () {
    expect(mapPlacementAd({'campaign_id': 1}), isNull);
    expect(mapPlacementAd({'title': 'x'}), isNull);
    expect(mapPlacementAd('nope'), isNull);
    expect(mapPlacementAds('nope'), isEmpty);
    expect(mapPlacementAds([{'campaign_id': 2, 'title': 'ok'}, 5]).length, 1);
  });
  test('long text is capped', () {
    final m = mapPlacementAd({'campaign_id': 1, 'title': 'a' * 500, 'description': 'b' * 900})!;
    expect((m['title'] as String).length, 120);
    expect((m['text'] as String).length, 300);
  });
}
