import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:network_image_mock/network_image_mock.dart';
import 'package:alsrori_app/screens/feed/post_composer_screen.dart';

Map<String, dynamic> ok(Map data) => {'statusCode': 200, 'body': {'data': data}};

void main() {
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

  Future<void> post(WidgetTester t) async {
    t.view.physicalSize = const Size(800, 1800);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(const ProviderScope(child: MaterialApp(home: PostComposerScreen())));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField).first, 'hello');
    await t.pump();
    await t.tap(find.text('Post'));
    await t.pumpAndSettle();
  }

  testWidgets('a 500 leaves the draft and says the post is not confirmed', (t) async {
    await mockNetworkImagesFor(() async {
      wire({'statusCode': 500, 'body': {'status': 'error'}});
      await post(t);
      expect(find.textContaining('Not confirmed'), findsOneWidget);
      expect(find.text('hello'), findsOneWidget, reason: 'the draft stays so nothing is lost');
      expect(find.text('Post'), findsOneWidget, reason: 'still on the composer, nothing resent by itself');
    });
  });

  testWidgets('a thrown network error is not called a failure either', (t) async {
    await mockNetworkImagesFor(() async {
      composerApi = (endpoint, {method, body}) async {
        if (endpoint == 'feed/modules') return ok({'audience_choice': 0});
        if (endpoint == 'feed/composer/options') return ok({'feelings': <dynamic>[], 'feeling_values': <dynamic>[]});
        throw Exception('socket closed');
      };
      await post(t);
      expect(find.textContaining('Not confirmed'), findsOneWidget);
      expect(find.text('hello'), findsOneWidget);
    });
  });

  testWidgets('a refusal shows the site message', (t) async {
    await mockNetworkImagesFor(() async {
      wire({'statusCode': 403, 'body': {'status': 'error', 'message': 'You are not allowed to post here'}});
      await post(t);
      expect(find.text('You are not allowed to post here'), findsOneWidget);
    });
  });
}
