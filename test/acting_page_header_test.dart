import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/providers/identity_provider.dart' show activePageId;
import 'package:alsrori_app/utilities/functions.dart' show actingPageHeaders;

/// The site's contract: `X-Acting-Page: <page_id>` on every request while a page speaks, and no
/// header at all while the person does.
void main() {
  tearDown(() => activePageId = '');

  test('the person sends no acting-page header', () {
    activePageId = '';
    expect(actingPageHeaders(), isEmpty);
  });

  test('a page speaks through the header, trimmed', () {
    activePageId = ' 13 ';
    expect(actingPageHeaders(), {'X-Acting-Page': '13'});
  });

  test('the header follows the identity mirror, not a copy of it', () {
    activePageId = '13';
    expect(actingPageHeaders(), {'X-Acting-Page': '13'});
    activePageId = '';
    expect(actingPageHeaders(), isEmpty);
  });
}
