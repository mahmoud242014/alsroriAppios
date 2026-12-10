import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/screens/feed/story_editor_screen.dart';
import 'package:alsrori_app/widgets/music_track.dart';

/// A story's picked track reaches the story through the site's pending step, and the publish
/// call reads it. If that step is refused the story must not be published at all: it would go
/// out silently without the song he chose, which is the failure he cannot see.
void main() {
  final calls = <String>[];
  final bodies = <Map<String, dynamic>?>[];

  setUp(() {
    calls.clear();
    bodies.clear();
  });

  tearDown(() {
    storyEditorPost = (endpoint, body) => Future.value({'statusCode': 404, 'body': {}});
  });

  void wire({required Map<String, dynamic> pending, Map<String, dynamic>? publish}) {
    storyEditorPost = (endpoint, body) async {
      calls.add(endpoint);
      bodies.add(body);
      if (endpoint == 'feed/music/pending') return pending;
      if (endpoint == 'feed/story/publish') {
        return publish ?? {'statusCode': 200, 'body': {'status': 'success', 'data': {'id': 1}}};
      }
      return {'statusCode': 404, 'body': {}};
    };
  }

  final track = MusicTrack.read({
    'music_kind': 'audio',
    'provider': 'openverse',
    'ref': '2c51e4eb',
    'audio': 'sounds/x.mp3',
    'audio_title': 'Piano Melody',
  })!;

  test('a refused pending step means the story is never published', () async {
    wire(pending: {'statusCode': 400, 'body': {'status': 'error', 'message': 'nope'}});
    final outcome = await publishStory(body: {'message': 'hello'}, track: track);
    expect(outcome.status, 'no_track');
    expect(calls, ['feed/music/pending'],
        reason: 'no publish call at all: the story must not go out without the track');
    expect(bodies.single, {'provider': 'openverse', 'ref': '2c51e4eb'});
  });

  test('an accepted pending step is followed by the publish, in that order', () async {
    wire(pending: {'statusCode': 200, 'body': {'status': 'success', 'data': {'ok': true}}});
    final outcome = await publishStory(body: {'message': 'hello'}, track: track);
    expect(outcome.status, 'ok');
    expect(calls, ['feed/music/pending', 'feed/story/publish']);
    expect(bodies.last, {'message': 'hello'});
  });

  test('a story with no track publishes straight away', () async {
    wire(pending: {'statusCode': 200, 'body': {'status': 'success'}});
    final outcome = await publishStory(body: {'message': 'hello'}, track: null);
    expect(outcome.status, 'ok');
    expect(calls, ['feed/story/publish']);
  });

  test('a refused publish keeps the site message for the toast', () async {
    wire(
      pending: {'statusCode': 200, 'body': {'status': 'success'}},
      publish: {'statusCode': 400, 'body': {'status': 'error', 'message': 'Story is too long'}},
    );
    final outcome = await publishStory(body: {'message': 'hello'}, track: track);
    expect(outcome.status, 'failed');
    expect(outcome.message, 'Story is too long');
  });
}
