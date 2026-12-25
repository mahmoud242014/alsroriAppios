import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/widgets/site_reaction_art.dart';

/// The picker and the badge under a post draw the website's own pictures, from the website's own
/// paths. Read off the live site on 25 Dec 2026: `content/themes/default/images/arx/react-<type>.svg`
/// for the six, and the uploaded file for a type whose picture was replaced (yay, on that account).
void main() {
  test('the seven types are the site\'s, in its order', () {
    expect(siteReactionTypes, ['like', 'love', 'haha', 'wow', 'sad', 'angry', 'yay']);
  });

  test('every type resolves to the site\'s own theme file', () {
    for (final t in siteReactionTypes) {
      expect(siteReactionUrl(t), 'https://alsrori.com/content/themes/default/images/arx/react-$t.svg');
    }
  });

  test('an uploaded picture wins over the theme file', () {
    final enabled = {
      'yay': {'image_url': 'https://pub-f9bde456413e4ec4b6452a31dbb0f952.r2.dev/uploads/photos/x.png'}
    };
    expect(siteReactionUrl('yay', enabled),
        'https://pub-f9bde456413e4ec4b6452a31dbb0f952.r2.dev/uploads/photos/x.png');
    expect(siteReactionUrl('like', enabled),
        'https://alsrori.com/content/themes/default/images/arx/react-like.svg');
  });

  test('an empty image_url falls back to the theme file, not to nothing', () {
    expect(siteReactionUrl('love', {'love': {'image_url': ''}}),
        'https://alsrori.com/content/themes/default/images/arx/react-love.svg');
  });
}
