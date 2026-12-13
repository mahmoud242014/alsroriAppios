import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/screens/feed/media_library_screen.dart';

/// The provider player is the provider's, and nothing else: these are the two things that decide
/// where it points and what it is allowed to load.
void main() {
  test('youtube and vimeo resolve to their own documented embed urls', () {
    expect(providerEmbedUrl('youtube', 'dQw4w9WgXcQ'),
        'https://www.youtube.com/embed/dQw4w9WgXcQ?playsinline=1&rel=0');
    expect(providerEmbedUrl('vimeo', '76979871'), 'https://player.vimeo.com/video/76979871');
  });

  test('an id the site did not store has no player', () {
    expect(providerEmbedUrl('youtube', ''), '');
    expect(providerEmbedUrl('vimeo', '   '), '');
    expect(providerEmbedUrl('', '123'), '');
    expect(providerEmbedUrl('dailymotion', 'x1'), '');
  });

  test('the allowed hosts are the provider\'s, never the site\'s', () {
    expect(providerHosts('youtube'), contains('www.youtube.com'));
    expect(providerHosts('vimeo'), contains('player.vimeo.com'));
    for (final provider in ['youtube', 'vimeo']) {
      expect(providerHosts(provider), isNot(contains('alsrori.com')));
      expect(providerHosts(provider), isNot(contains('www.alsrori.com')));
    }
    expect(providerHosts(''), isEmpty);
  });
}
