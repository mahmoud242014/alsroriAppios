import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/utilities/story_audio.dart';
import 'package:alsrori_app/widgets/music_card.dart';

/// The site stores a story's track as one `story_audio` JSON object and reads it back out
/// of the story's media envelope as audio, audio_title, audio_artist and audio_cover, with
/// audio a path relative to its own uploads. These are the two halves of that contract.
void main() {
  group('what the app sends', () {
    test('the path the upload returned, with the track beside it and no music id', () {
      final payload = storyAudioPayload(
        source: 'sounds/2026/12/track.mp3',
        title: 'Nights',
        artist: 'Someone',
      );
      expect(payload, {'source': 'sounds/2026/12/track.mp3', 'title': 'Nights', 'artist': 'Someone'});
      expect(payload.containsKey('music_id'), isFalse);
      expect(payload.containsKey('id'), isFalse);
    });

    test('blanks are left out rather than sent as empty fields', () {
      expect(storyAudioPayload(source: ' sounds/x.mp3 ', title: '  ', artist: ''), {'source': 'sounds/x.mp3'});
      expect(storyAudioPayload(source: 'a.mp3', artist: ' A '), {'source': 'a.mp3', 'artist': 'A'});
    });

    test('a cover rides on this field when there is one', () {
      expect(storyAudioPayload(source: 'a.mp3', cover: 'covers/c.jpg'),
          {'source': 'a.mp3', 'cover': 'covers/c.jpg'});
    });

    test('the chip label never invents an artist', () {
      expect(storyAudioLabel('Nights', 'Someone'), 'Nights • Someone');
      expect(storyAudioLabel('Nights', ''), 'Nights');
      expect(storyAudioLabel('', 'Someone'), 'Someone');
      expect(storyAudioLabel(' ', ' '), '');
    });
  });

  group('what the app reads back', () {
    test('the four envelope fields draw a track, with the uploads path resolved', () {
      final music = musicOf({
        'story_id': 7,
        'audio': 'sounds/2026/12/track.mp3',
        'audio_title': 'Nights',
        'audio_artist': 'Someone',
      });
      expect(music, isNotNull);
      expect(musicTitleOf(music!), 'Nights');
      expect(musicArtistOf(music), 'Someone');
      expect(musicAudioUrlOf(music), 'https://alsrori.com/content/uploads/sounds/2026/12/track.mp3');
      expect(musicCoverUrlOf(music), '');
    });

    test('the same four fields inside the music object work too', () {
      final music = musicOf({
        'music': {'audio': 'content/uploads/sounds/x.mp3', 'audio_title': 'T', 'audio_cover': 'covers/c.jpg'},
      });
      expect(musicTitleOf(music!), 'T');
      expect(musicAudioUrlOf(music), 'https://alsrori.com/content/uploads/sounds/x.mp3',
          reason: 'a path that already names the uploads folder is not given it twice');
      expect(musicCoverUrlOf(music), 'https://alsrori.com/content/uploads/covers/c.jpg');
    });

    test('a full URL is left exactly as the site sent it', () {
      final music = musicOf({'music': {'title': 'T', 'audio_url': 'https://cdn.test/a.mp3'}});
      expect(musicAudioUrlOf(music!), 'https://cdn.test/a.mp3');
    });

    test('a story with no track still means no music', () {
      expect(musicOf({'story_id': 7, 'audio': '', 'audio_title': ''}), isNull);
      expect(musicOf({'story_id': 7}), isNull);
    });
  });
}
