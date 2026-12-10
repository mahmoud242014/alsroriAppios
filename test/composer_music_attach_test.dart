import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:network_image_mock/network_image_mock.dart';

import 'package:alsrori_app/screens/feed/post_composer_screen.dart';
import 'package:alsrori_app/widgets/music_search.dart';

/// The picked track rides on the post as a second call after the publish. If that call
/// fails the post is already out, so the composer must say so instead of reporting a clean
/// success, and it retries once with the same event id so the site cannot attach twice.
Map<String, dynamic> ok(Map<String, dynamic> data) => {
      'statusCode': 200,
      'body': {'status': 'success', 'data': data},
    };

void main() {
  final attachBodies = <Map<String, dynamic>>[];

  tearDown(() {
    composerApi = (endpoint, {method, body}) => Future.value({'statusCode': 404, 'body': {}});
    musicApi = (endpoint, {method = 'GET', body, query}) async => {'statusCode': 404, 'body': {}};
    attachBodies.clear();
  });

  /// Publishes a text post carrying one picked track and returns the composer's outcome.
  Future<String?> publish(WidgetTester t, {required bool attachSucceeds}) async {
    composerApi = (endpoint, {method, body}) async {
      switch (endpoint) {
        case 'feed/modules':
          return ok({'audience_choice': 0});
        case 'feed/composer/options':
          return ok({'feelings': <dynamic>[], 'feeling_values': <dynamic>[], 'can_add_location': false});
        case 'feed/post/publish':
          return ok({'post_id': '99'});
      }
      return {'statusCode': 404, 'body': {}};
    };
    musicApi = (endpoint, {method = 'GET', body, query}) async {
      if (endpoint == 'feed/music/search') {
        return ok({
          'results': [
            {
              'kind': 'audio',
              'id': 10,
              'title': 'Piano Melody',
              'creator': 'benpm',
              'duration': 10,
              'license': 'by',
              'audio_url': 'https://cdn.test/piano.mp3',
            },
          ],
        });
      }
      if (endpoint == 'feed/music/attach') {
        attachBodies.add(Map<String, dynamic>.from(body ?? const {}));
        return attachSucceeds
            ? ok({'attached': true})
            : {'statusCode': 500, 'body': {'status': 'error', 'message': 'no'}};
      }
      return {'statusCode': 404, 'body': {}};
    };

    String? result;
    t.view.physicalSize = const Size(800, 1800);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    return mockNetworkImagesFor(() async {
      await t.pumpWidget(ProviderScope(
        child: MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  key: const Key('open'),
                  onPressed: () async {
                    result = await Navigator.of(context).push<String>(MaterialPageRoute(
                        builder: (_) => const PostComposerScreen(), fullscreenDialog: true));
                  },
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      ));
      await t.tap(find.byKey(const Key('open')));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField).first, 'with a track');
      await t.pump();

      /* pick a track: the picker searches the site, and the row hands the track back */
      await t.tap(find.byKey(const ValueKey('pick-music')));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('music_search_field')), 'piano');
      await t.pump(const Duration(milliseconds: 500));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('music_row_10')), findsOneWidget);
      await t.tap(find.byKey(const Key('music_row_10')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('composer_music_chip')), findsOneWidget);

      await t.tap(find.text('Post'));
      await t.pumpAndSettle();
      return result;
    });
  }

  testWidgets('a post with a track attaches it and reports a clean success', (t) async {
    final result = await publish(t, attachSucceeds: true);
    expect(result, 'ok');
    expect(attachBodies, hasLength(1));
    expect(attachBodies.single['post_id'], '99');
    expect(attachBodies.single['provider'], 'openverse');
    expect(attachBodies.single['ref'], '10');
    expect(attachBodies.single['event_id'], isNotEmpty);
  });

  testWidgets('a failed attach retries once with the same event id, then says the track was lost', (t) async {
    final result = await publish(t, attachSucceeds: false);
    expect(result, 'ok_no_music', reason: 'the post is out, so the result must not read as a clean success');
    expect(attachBodies, hasLength(2), reason: 'one retry, no more');
    expect(attachBodies[0]['event_id'], attachBodies[1]['event_id'],
        reason: 'the same key, so the site cannot attach the same track twice');
  });
}
