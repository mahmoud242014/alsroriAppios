import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:network_image_mock/network_image_mock.dart';

import 'package:alsrori_app/screens/feed/feed_screen.dart' show PostCard;
import 'package:alsrori_app/screens/feed/post_composer_screen.dart';
import 'package:alsrori_app/utilities/functions.dart' show isProcessingPost;

/// A video post is accepted by the server before its conversion finishes: the 200 carries
/// processing=true and the post is visible only to its author until that clears. The composer used
/// to report a plain success, so a video that never appeared read as published and fine.
Map<String, dynamic> ok(Map data) => {'statusCode': 200, 'body': {'data': data}};

void main() {
  test('a processing post is recognised in each shape the site uses', () {
    expect(isProcessingPost({'processing': true}), isTrue);
    expect(isProcessingPost({'processing': '1'}), isTrue);
    expect(isProcessingPost({'post_processing': 1}), isTrue);
    expect(isProcessingPost({'is_processing': 'true'}), isTrue);
    expect(isProcessingPost({'processing': false}), isFalse);
    expect(isProcessingPost({'processing': '0'}), isFalse);
    expect(isProcessingPost({'post_id': '1'}), isFalse);
  });

  group('the composer reports a still-processing post as published but not ready', () {
    void wire(Map<String, dynamic> publish) {
      composerApi = (endpoint, {method, body}) async {
        switch (endpoint) {
          case 'feed/modules':
            return ok({'audience_choice': 0});
          case 'feed/composer/options':
            return ok({'feelings': <dynamic>[], 'feeling_values': <dynamic>[], 'can_add_location': false});
          case 'feed/post/publish':
            return publish;
        }
        return {'statusCode': 404, 'body': {}};
      };
    }

    Future<String?> publish(WidgetTester t) async {
      String? result;
      t.view.physicalSize = const Size(800, 1800);
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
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
      await t.enterText(find.byType(TextField).first, 'hello');
      await t.pump();
      await t.tap(find.text('Post'));
      await t.pumpAndSettle();
      return result;
    }

    testWidgets('processing=true closes the composer with the processing outcome', (t) async {
      await mockNetworkImagesFor(() async {
        wire(ok({'processing': true}));
        expect(await publish(t), 'processing');
      });
    });

    testWidgets('a finished post still closes with the plain success outcome', (t) async {
      await mockNetworkImagesFor(() async {
        wire(ok({'processing': false}));
        expect(await publish(t), 'ok');
      });
    });

    testWidgets('a post awaiting approval keeps its own outcome', (t) async {
      await mockNetworkImagesFor(() async {
        wire(ok({'pending_approval': true, 'processing': true}));
        expect(await publish(t), 'pending');
      });
    });
  });

  testWidgets('a post the server marks as processing is labelled in the feed', (t) async {
    await mockNetworkImagesFor(() async {
      Map<String, dynamic> post(Map<String, dynamic> extra) => {
            'post_id': '1',
            'post_type': 'video',
            'privacy': 'public',
            'time': DateTime.now().toUtc().subtract(const Duration(hours: 1)).toString().split('.').first,
            'text_plain': 'my video',
            'post_author_name': 'Mahmoud Ali',
            'post_author_picture': 'https://example.com/avatar.jpg',
            'reactions_total_count': 0,
            'comments': '0',
            'shares': '0',
            ...extra,
          };
      await t.pumpWidget(ProviderScope(
        child: MaterialApp(home: Scaffold(body: PostCard(post: post({'processing': '1'})))),
      ));
      await t.pump();
      expect(find.byKey(const Key('post_processing')), findsOneWidget);
      await t.pumpWidget(ProviderScope(
        child: MaterialApp(home: Scaffold(body: PostCard(post: const {}))),
      ));
      await t.pump();
      expect(find.byKey(const Key('post_processing')), findsNothing);
    });
  });
}
