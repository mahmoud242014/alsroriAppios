import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/screens/feed/developer_portal_screen.dart';

/// The developer portal is the site's own pages: the app only has to point at the right one.
///
/// The screen itself is a webview, which cannot be rendered in a widget test without the platform
/// view, so what is proven here is the address it opens; the pages behind it are the site's.
void main() {
  test('the portal opens the site path, with a leading slash either way', () {
    expect(developerPortalUrl('/developers'), 'https://alsrori.com/developers');
    expect(developerPortalUrl('developers'), 'https://alsrori.com/developers');
    expect(developerPortalUrl('/developers/apps'), 'https://alsrori.com/developers/apps');
    expect(developerPortalUrl('/developers/edit/17'), 'https://alsrori.com/developers/edit/17');
    expect(developerPortalUrl('/developers/share'), 'https://alsrori.com/developers/share');
  });

  test('an empty path is the portal itself, never the site root', () {
    expect(developerPortalUrl(''), 'https://alsrori.com/developers');
    expect(developerPortalUrl('   '), 'https://alsrori.com/developers');
  });
}
