import 'package:flutter_test/flutter_test.dart';
import 'package:alsrori_app/widgets/site_page_view.dart';

void main() {
  test('site paths become absolute site URLs', () {
    expect(sitePageUrl('market/orders'), 'https://alsrori.com/market/orders');
    expect(sitePageUrl('/market/orders'), 'https://alsrori.com/market/orders');
    expect(sitePageUrl('events/12'), 'https://alsrori.com/events/12');
    expect(sitePageUrl('  support/tickets/4  '), 'https://alsrori.com/support/tickets/4');
  });

  test('a path that is not a plain site path is refused', () {
    expect(sitePageUrl(''), '');
    expect(sitePageUrl('/'), '');
    expect(sitePageUrl('https://evil.test/x'), '');
    expect(sitePageUrl('//evil.test/x'), '');
    expect(sitePageUrl('a/../../etc/passwd'), '');
    expect(sitePageUrl(r'a\b'), '');
    expect(sitePageUrl('javascript:alert(1)'), '');
  });

  test('the viewer only navigates inside the site', () {
    expect(isSiteTarget('https://alsrori.com/market/orders'), true);
    expect(isSiteTarget('https://www.alsrori.com/events/1'), true);
    expect(isSiteTarget('https://evil.test/alsrori.com'), false);
    expect(isSiteTarget('https://alsrori.com.evil.test/'), false);
    expect(isSiteTarget('ftp://alsrori.com/'), false);
    expect(isSiteTarget(''), false);
  });

  test('no context or an empty path opens nothing', () async {
    expect(await openSitePage(null, 'market/orders'), false);
    expect(await openSitePage(null, ''), false);
  });
}
