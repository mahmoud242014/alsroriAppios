import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:network_image_mock/network_image_mock.dart';
import 'package:alsrori_app/screens/feed/post_composer_screen.dart';

Map<String, dynamic> ok(Map data) => {'statusCode': 200, 'body': {'data': data}};

void main() {
  final published = <Map<String, dynamic>>[];
  void wire() {
    published.clear();
    composerApi = (endpoint, {method, body}) async {
      switch (endpoint) {
        case 'feed/modules':
          return ok({'audience_choice': 1});
        case 'feed/composer/options':
          return ok({'feelings': [], 'feeling_values': [], 'can_add_location': false});
        case 'feed/post/publish':
          published.add(Map<String, dynamic>.from(body!));
          return ok({'post_id': 1});
      }
      return {'statusCode': 404, 'body': {}};
    };
  }

  testWidgets('space post: space_type and space_id are sent, privacy forced public, no audience menu', (t) async {
    await mockNetworkImagesFor(() async {
      wire();
      t.view.physicalSize = const Size(800, 1800);
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      await t.pumpWidget(const ProviderScope(
          child: MaterialApp(home: PostComposerScreen(spaceType: 'group', spaceId: '7', spaceTitle: 'Flutter Group'))));
      await t.pumpAndSettle();
      /* the space chip replaces the audience menu even though the site allows choosing */
      expect(find.byKey(const ValueKey('space-chip')), findsOneWidget);
      expect(find.byKey(const ValueKey('audience-menu')), findsNothing);
      await t.enterText(find.byType(TextField).first, 'hello group');
      await t.pumpAndSettle();
      await t.tap(find.text('Post'));
      await t.pumpAndSettle();
      expect(published.length, 1);
      expect(published[0]['space_type'], 'group');
      expect(published[0]['space_id'], '7');
      expect(published[0]['privacy'], 'public');
    });
  });

  testWidgets('plain post: no space keys are sent', (t) async {
    await mockNetworkImagesFor(() async {
      wire();
      t.view.physicalSize = const Size(800, 1800);
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      await t.pumpWidget(const ProviderScope(child: MaterialApp(home: PostComposerScreen())));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('space-chip')), findsNothing);
      await t.enterText(find.byType(TextField).first, 'hello');
      await t.pumpAndSettle();
      await t.tap(find.text('Post'));
      await t.pumpAndSettle();
      expect(published.length, 1);
      expect(published[0].containsKey('space_type'), isFalse);
      expect(published[0].containsKey('space_id'), isFalse);
    });
  });
}
